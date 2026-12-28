# Conversation archive

This checkout contains the handoff batch and the original transcripts supplied
by the archive owner. Both are tab-separated text. Each record contains a
sequence number, a role, and the full message or tool content. Compare records
in sequence within each conversation.

The `transcripts` utility opens the local batch.

```sh
./transcripts summary
./transcripts list
./transcripts expected CONVERSATION
./transcripts export CONVERSATION
```

The import summary shows conversation availability and initial prompt
retention. The original transcripts are under `source/` and the archive
copies are under `export/`.
