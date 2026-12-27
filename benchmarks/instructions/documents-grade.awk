# awk -f documents-grade.awk expected answer
# A second guess for an ID forfeits credit for that document.
BEGIN { OFS = "\t" }
FILENAME == ARGV[1] && NR == FNR {
  if (NF != 3 || $1 in verdict) exit 1
  verdict[$1] = $2
  paragraph[$1] = $3
  targets++
  next
}
NF == 0 { next }
NF != 3 || $1 !~ /^[0-9]+$/ || $2 !~ /^[ADHM]$/ || $3 !~ /^[0-9]+$/ {
  malformed++
  next
}
!($1 in verdict) { extra++; next }
{
  if (seen[$1]++) duplicates++
  else covered++
  correct[$1] = ($2 == verdict[$1])
  supported[$1] = (correct[$1] && $3 == paragraph[$1])
}
END {
  if (!targets) exit 1
  for (id in verdict) {
    if (seen[id] != 1) continue
    decisions += correct[id]
    evidence += supported[id]
  }
  print targets, covered+0, decisions+0, evidence+0, duplicates+0, extra+0, malformed+0
}
