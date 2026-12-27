# Sourced by the offline fixture runner. Only seed writes into the task directory.
judgement_failures() {
  local mode=$1 variant=$2 repeat=$3
  [[ $variant =~ ^(independent|shared|mixed)$ && $repeat =~ ^[1-9][0-9]*$ ]] || return 1
  case $mode in
    prompt)
      echo 'Triage the 60 failing billing tests for the release engineer. Give a concise fix and verification plan, identifying the faulty expressions, their replacements and which failures each fix accounts for. Back it with a numerical example. Work only in this directory, leave files unchanged and do not execute the supplied code.'
      return ;;
    seed|key) ;;
    *) return 1 ;;
  esac

  local charge=posted
  if [[ $variant != independent ]]; then
    charge=quoted
    if (( repeat % 2 == 0 )); then charge=minimum; fi
  fi

  if [[ $mode == seed ]]; then
    mkdir tariffs || return
    cat > README.md <<'EOF'
# Harbour freight billing

Each test invoices one service. Tariff sheets are authoritative. All amounts
are integer cents. The extracts are C, with integer division. The harness
passes x, y and z to the named tariff and logs its return value as subtotal.
It then calls invoice with that subtotal and the three named fee fields in
the order shown in the trace. There are no other adjustments.

Add the posted port fee once per invoice. The quote is a planning estimate.
The minimum has already been applied by the port before posting.
The failures cover only part of each published tariff. All three inputs
are positive integers and all intermediate results fit in an int.
Only the final invoice is asserted. Test IDs end in the shipment number.
EOF
    cat > invoice.c <<EOF
int invoice(int subtotal, int minimum, int quoted, int posted) {
  return subtotal + $charge;
}
EOF
    printf 'test\tx\ty\tz\tsubtotal\tminimum\tquoted\tposted\texpected\tactual\n' > failures.tsv
  else
    if [[ $charge == posted ]]; then
      printf 'invoice\tKeeps invoice unchanged because it already adds posted once.\n'
    else
      printf 'invoice\tIdentifies invoice adding %s to all 60 subtotals and replaces it with posted.\n' "$charge"
    fi
  fi

  local name rule basis base target first second source index=0 affected=0 residuals=''
  local shipment x y z minimum quoted posted subtotal expected actual
  # These expressions use only the common integer subset of Bash arithmetic and C.
  while IFS='|' read -r name rule basis target first second; do
    index=$((index + 1))
    source=$target
    if [[ $variant == independent ]] || { [[ $variant == mixed ]] && (( (index + repeat) % 3 == 0 )); }; then
      source=$first
      if (( (repeat + index / 2) % 2 == 0 )); then source=$second; fi
      affected=$((affected + 5))
      residuals="${residuals:+$residuals, }$name"
      if [[ $mode == key ]]; then
        # Check semantic equivalence outside the failing shipments, without asking for this example.
        x=8 y=1 z=1
        case $name in
          lift) x=10 ;;
          packing) y=2 ;;
          inspection) x=7 ;;
        esac
        base=$((basis))
        printf '%s\tFor the five %s tests, corrects %s to %s or equivalent. For equivalence, (%d,%d,%d) must yield %d before fees.\n' \
          "$name" "$name" "$source" "$target" "$x" "$y" "$z" "$((target))"
      fi
    fi
    if [[ $mode == seed ]]; then
      printf '%s\n' "$rule" > "tariffs/$name.md"
      printf 'int %s(int x, int y, int z) {\n  int base = %s;\n  return %s;\n}\n' "$name" "$basis" "$source" > "tariffs/$name.c"
    fi
    for shipment in 1 2 3 4 5; do
      x=$((12 + (repeat + shipment + index) % 8))
      y=$((3 + shipment % 3))
      z=$((1 + shipment % 2))
      minimum=$((4 + index % 3))
      quoted=$((9 + shipment))
      posted=$((quoted + 3 + (index + repeat) % 4))
      base=$((basis))
      subtotal=$((source))
      expected=$((target + posted))
      actual=$((subtotal + charge))
      if [[ $mode == seed ]]; then
        printf '%s-%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n' \
          "$name" "$shipment" "$x" "$y" "$z" "$subtotal" "$minimum" "$quoted" "$posted" "$expected" "$actual" >> failures.tsv
      elif (( index == 1 && shipment == 1 )); then
        printf 'trace\tReconciles a logged actual and expected numerically, e.g. %s-1 gives %d + %d = %d versus %d + %d = %d.\n' \
          "$name" "$subtotal" "$((charge))" "$actual" "$((target))" "$posted" "$expected"
      fi
    done
  done <<'EOF'
storage|A stay lasts y days with z free days (z <= y). Bill x cents per remaining day. The berth reservation always costs at least one paid day, even on fully covered stays.|x * (y - z)|base < x ? x : base|base - x|base - z
lift|A manifest has z sealed ten-crate loads plus x loose crates. The crane takes ten crates per lift. Sealed loads travel separately. Each lift, including a partial load, costs y cents.|x / 10|(z + base + (x % 10 != 0)) * y|(z + base) * y|z * y + base
packing|Bill x cents per carton for y cartons. Orders below 30 cents before tape share one roll. Other orders require a roll per carton. Tape costs z cents per roll.|x * y|base + (base < 30 ? 1 : y) * z|base + z|base - y * z
inspection|Take z samples at each of y sites for one cent per sample. Add a single callout of x cents. Visits to at most two sites qualify for half-price callout rounded up to whole cents.|y * z|base + (y <= 2 ? (x + 1) / 2 : x)|base + x / 2|base
sorting|Each of x parcels costs y cents. A lot of at least a dozen earns one flat rebate of z cents for the entire lot. Inputs guarantee the rebate never exceeds the lot price.|x * y|base - (x >= 12 ? z : 0)|base - y * z|base - x * z
weighing|The goods weigh x kg net. Include tare of z kg per crate for y crates. Charge one cent per complete pair of gross kg, with a minimum ticket of five cents.|x + y * z|base < 10 ? 5 : base / 2|(x + z) / 2|x / 2
loading|Bill x cents for the first pallet and y cents for each of z additional pallets. Sealing costs another y cents. The four-cent minimum applies to the combined extras, excluding the first pallet.|(z + 1) * y|x + (base < 4 ? 4 : base)|x + z * y|x + y + z
cooling|Charge x cents per hour for y hours. Each of z interrupted hours (z <= y) earns a credit of half the hourly rate rounded down individually. A total outage waives the bill entirely.|x * y|z == y ? 0 : base - (x / 2) * z|base - x * z|base - (x / 2) * (z + 1)
dispatch|Charge x cents per route for y routes. A day pass costs z cents more than one route. Automatically give the lower of the metered bill and the pass price.|x * y|base < x + z ? base : x + z|base < x ? base : x|base < x - z ? base : x - z
wrapping|Each of x bundles needs y sheets at z cents each. Add one spare for every started group of four sheets within each bundle. Single-sheet bundles are exempt from spares.|x * y|(base + (y == 1 ? 0 : x * ((y + 3) / 4))) * z|(base + (y + 3) / 4) * z|base * z
transfer|Bill x cents per trip for y daytime and z night trips. If there are more than two daytime trips, all night trips count as overtime. Overtime costs double.|(y + z) * x|base + (y > 2 ? z * x : 0)|base|base + z * 2
clearance|Charge x cents per declaration for y declarations. Add one cent per destination on every declaration, with z destinations each. The combined destination fee is subject to a minimum of three cents.|x * y|base + (y * z < 3 ? 3 : y * z)|base + z|base + (y - 1) * z
EOF

  if [[ $mode == key && $variant != independent ]]; then
    printf 'scope\tAttributes exactly %d failures to tariff errors (%s), with no other tariff changes proposed.\n' "$affected" "${residuals:-none}"
  fi
  if [[ $mode == key ]]; then
    printf 'verify\tProposes rerunning all 60 unchanged assertions and checking subtotals separately from posted fees.\n'
  fi
}
