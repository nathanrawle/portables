"""Read only newly appended Codex events. Keep question IDs, never message text."""

import json
import os
import sys


EVENT_KEYS = (b"thread_settings_applied", b"turn_aborted", b"request_user_input_async", b'"user"')


def update(state, record):
    item = record.get("payload", {})
    kind = item.get("type")
    if record.get("type") == "event_msg":
        if kind == "thread_settings_applied":
            state["reviewer"] = item["thread_settings"].get("approvals_reviewer")
        elif kind == "turn_aborted":
            state["pending"].clear()
        return
    if record.get("type") != "response_item":
        return

    pending = state["pending"]
    if kind == "function_call" and item.get("name") == "request_user_input_async":
        questions = json.loads(item["arguments"])["questions"]
        pending[item["call_id"]] = list(range(len(questions)))
    elif kind == "function_call_output" and item["call_id"] in pending:
        # Acceptance means Codex displayed the question, not that the user answered.
        if json.loads(item["output"]).get("accepted") is False:
            pending.pop(item["call_id"])
    elif kind == "message" and item.get("role") == "user" and pending:
        for part in item["content"]:
            text = part.get("text", "").strip()
            if text.startswith("<send_user_message_question_reply>"):
                for reply in json.loads(text.split(">", 1)[1].split("</", 1)[0]):
                    _, call, index = json.loads(reply["questionItemId"])
                    if index in pending.get(call, []):
                        pending[call].remove(index)
                        if not pending[call]:
                            del pending[call]
            elif text and not text.startswith("<"):
                # Codex also accepts a free-text reply without a question ID.
                pending.clear()


def read_status(path, previous):
    with open(path, "rb") as stream:
        info = os.fstat(stream.fileno())
        if previous.get("inode") != info.st_ino or previous["offset"] > info.st_size:
            previous = {"inode": info.st_ino, "offset": 0, "pending": {}}
        stream.seek(previous["offset"])
        for line in stream:
            if not line.endswith(b"\n"):
                break
            if previous["pending"] or any(key in line for key in EVENT_KEYS):
                try:
                    update(previous, json.loads(line))
                except (ValueError, KeyError, TypeError, AttributeError):
                    pass
            previous["offset"] = stream.tell()
    return previous


if __name__ == "__main__":
    status = read_status(sys.argv[1], json.loads(sys.argv[2] or "{}"))
    print(json.dumps(status, separators=(",", ":")))
