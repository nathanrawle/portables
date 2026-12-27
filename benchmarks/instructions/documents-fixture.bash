# Render the same facts twice. Only the seed pass writes to the disposable directory.
seed_documents() { booking_documents seed "$@"; }
document_key() { booking_documents key "$@"; }

booking_documents() {
  local mode=$1 id=$2 repeat=$3
  [[ $repeat =~ ^[1-9][0-9]*$ ]] || return 1
  awk -F '\t' -v mode="$mode" -v task="$id" -v seed="$repeat" '
    # Avoid differences between awk implementations of srand/rand.
    function pick(n) {
      seed = (seed * 48271) % 2147483647
      return 1 + int(n * seed / 2147483647)
    }

    function shuffle(a, n,   i,j,t) {
      for (i = 1; i <= n; i++) {
        j = pick(i)
        t = a[j]
        a[j] = i
        if (j != i) a[i] = t
      }
    }

    function emit(id, n, verdict, evidence,   i,file) {
      file = sprintf("%03d.txt", id)
      if (mode == "seed") {
        for (i = 1; i <= n; i++) print i ". " paragraph[i] > file
        close(file)
      } else if (evidence) {
        printf "%03d %s %d\n", id, verdict, evidence
      }
    }

    function booking(id,   room,day,marker,i,r,rev,status,target,start,end,except,decision,top,best,code) {
      room = pick(5)
      day = 10 + pick(10)
      marker = (id in flagged) ? 1 + pick(6) : 0
      paragraph[1] = "The choir requested " hall[room] " for day " day "."
      shuffle(order, 6)
      shuffle(revisions, 6)
      shuffle(outcomes, 3)
      # Shuffle two conflicting valid rulings and four near misses independently of priority.
      for (i = 2; i <= 7; i++) {
        r = order[i-1]
        rev = 10 * revisions[i-1] + pick(10)
        decision = r <= 2 ? outcomes[r] : pick(3)
        status = r == 3 ? "Draft" : "Signed"
        target = r == 5 ? room % 5 + 1 : room
        start = day - 2 - pick(5)
        end = day + 2 + pick(5)
        if (r == 6) {
          if (pick(2) == 1) start = day + 1
          else end = day - 1
        }
        except = start + pick(end - start + 1) - 1
        if (except == day) except = start
        if (r == 4) except = day
        if (pick(2) == 1)
          paragraph[i] = status " revision " rev ". For " hall[target] " from day " start \
            " through day " end ", except day " except ", " ruling[decision] "."
        else
          paragraph[i] = status " revision " rev ". " finding[decision] " in " hall[target] \
            " on days " start " to " end " inclusive, excluding day " except "."
        if (r <= 2 && rev > top) {
          top = rev
          best = i
          code = label[decision]
        }
      }
      if (marker) paragraph[marker] = paragraph[marker] " Archive tag Tern-17."
      if (task == "lookup") emit(id, 7, "M", marker)
      else emit(id, 7, code, best)
    }

    function linked(n,   step,id,state,i,best) {
      shuffle(chain, n-1)
      chain[0] = 0
      state = 3
      for (step = 0; step < n; step++) {
        id = 1 + chain[step]
        paragraph[1] = step == n-1 ? "This closes the file." : \
          sprintf("After this decision, continue with note %03d.", 1 + chain[step+1])
        shuffle(inputs, 3)
        shuffle(outputs, 3)
        for (i = 1; i <= 3; i++) {
          paragraph[i+1] = "If the incoming booking is " condition[inputs[i]] \
            ", it leaves this desk " condition[outputs[i]] "."
          if (state == inputs[i]) best = i
        }
        state = outputs[best]
        emit(id, 4, label[state], best+1)
      }
    }

    $1 == task {
      seed = seed * 7919 % 2147483647
      split("Ash Birch Cedar Maple Oak", hall, " ")
      split("A D H", label, " ")
      split("approved|denied|on hold", condition, /[|]/)
      split("the choir may book|the choir may not book|the choir must await a decision", ruling, /[|]/)
      split("Permission granted|Permission refused|Decision deferred", finding, /[|]/)
      for (k = 0; k < 3; k++) flagged[100*k + pick(100)] = 1
      if (task == "linked") linked($2)
      else for (d = 1; d <= $2; d++) booking(d)
      found = 1
    }
    END { if (!found) exit 1 }
  ' "$here/documents-cases.tsv"
}
