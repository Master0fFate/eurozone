BEGIN {
  OFS="\t"
  while ((getline row < state) > 0) {
    if (split(row, part, "\t") == 4 && part[1] == "xkb" && part[2] ~ /^[1-4]$/ &&
        part[3] ~ /^[[:alnum:]_]+$/ && part[3] != "EuroSign") {
      previous[part[2]]=part[3]
      layout[part[2]]=part[4]
      expected++
    }
  }
  close(state)
}
$1 ~ /^name\[group[1-4]\]=/ {
  names[substr($1, 11, 1)]=$0
}
$1 == "key" && $2 == "<AE04>" { target=1 }
target && ($1 == "key" || $1 ~ /^symbols\[Group[1-4]\]/) {
  g=($1 == "key" ? 1 : substr($1, 14, 1))
  if (match($0, /\[[[:space:]]*4,[[:space:]]*[[:alnum:]_]+/)) {
    start=RSTART
    size=RLENGTH
    lead=substr($0,1,start+size-1)
    sub(/.*,[[:space:]]*/, "", lead)
    rest=substr($0,start+size)
    signature=names[g] substr(rest,1,index(rest,"]"))
    gsub(/[[:space:]]+/, "", signature)
    replacement=lead
    owned=(g in previous && layout[g] == signature)
    if (action == "status") {
      if (owned && lead == "EuroSign") live++
    } else if (action == "enable") {
      if (lead == "EuroSign" && !owned) native++
      else if (lead != "NoSymbol" && lead != "VoidSymbol" && lead !~ /^[0-9]$/) {
        print "xkb",g,(lead == "EuroSign" ? previous[g] : lead),signature >> output
        replacement="EuroSign"
        enabled++
      }
    } else if (action == "disable" && lead == "EuroSign" && owned) {
      replacement=previous[g]
    }
    if (replacement != lead) {
      $0=substr($0,1,start+size-1-length(lead)) replacement rest
      changes++
    }
  }
}
target && /};/ { target=0 }
action != "status" { print }
END {
  if (action == "status") exit !(expected && expected == live)
  if (action == "enable" && !enabled) {
    if (native) print "Shift+4 already produces the euro sign on this layout. No change needed." > "/dev/stderr"
    else print "No compatible Shift+4 found. Layouts with a shifted digit are left alone." > "/dev/stderr"
    exit 1
  }
  if (!changes) exit 3
}
