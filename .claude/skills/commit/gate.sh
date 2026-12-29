#!/bin/sh
# Ключалката на скила commit. Спира всеки commit (освен във временните клонове
# bolt-* на AI-DLC), който не е прегледан, и всеки push, който потребителят не е
# разрешил с „пушни“. Пази от грешка, не от някой, който нарочно я изключва.
#
#   install                  слага ключалката в този клонинг
#   status                   показва дали е сложена и какво чака
#   prepare [--amend]        запомня подготвеното (index) и съобщението от stdin
#   prepare --from <oid>     същото, по commit, който ключалката е спряла
#   commit                   прави commit, разрешен с „комитни“
#   commit-reviewed          прави прегледания commit без „комитни“; не в main и
#                            не за правилата и самата ключалка
#   prepare-push [remote] [ref]   запомня какво ще се качи
#   scan [commit...]         търси лични данни в commit-ите, които чакат качване
#   push                     прави разрешения push
#
# Викат се само от git и Claude Code: reftx, pre-push, on-prompt, guard-tool.
set -u

cmd=${1:-status}
[ $# -gt 0 ] && shift

say() { printf '%s\n' "commit-gate: $*"; }
die() { say "$*" >&2; exit 1; }

if [ "$cmd" = guard-tool ]; then
  # Fail-open при счупен вход: тук се спират само познатите заобикаляния.
  perl -MJSON::PP -e '
    local $/; my $in = eval { decode_json(<STDIN>) } or exit 0;
    my $t = $in->{tool_input} || {};
    my $c = $t->{command} // ""; my $f = $t->{file_path} // "";
    my $bad = $f =~ m{\.git[/\\]+(hooks|commit-gate)}i
      || $c =~ m{hooksPath|\.git[/\\]+hooks|commit-gate[/\\]|\bon-prompt\b|\bupdate-ref\b}i
      || ($c =~ /\bpush\b/ && $c =~ /--no-verify/);
    if ($bad) {
      print STDERR "commit-gate: тази команда заобикаля ключалката за commit и push. Ползвай скила commit.\n";
      exit 2;
    }'
  exit $?
fi

if [ "$cmd" = on-prompt ]; then
  word=$(perl -MJSON::PP -e '
    use utf8; local $/; my $in = eval { decode_json(<STDIN>) } or exit 0;
    exit 0 if $in->{agent_id};
    my $p = $in->{prompt} // "";
    $p =~ s{^(?:\s*<(ide_[a-z_]+|system-reminder)>.*?</\1>)+}{}s;
    $p =~ s/^\s+|[\s.!]+$//g; $p = lc $p;
    print $p eq "комитни" ? "commit" : $p eq "пушни" ? "push" : "";')
  [ -n "$word" ] || exit 0
  cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
fi

common=$(git rev-parse --path-format=absolute --git-common-dir) || exit 1
S=$common/commit-gate
mkdir -p "$S" || exit 1
[ -f "$S/approved" ] || : > "$S/approved"
# Направените без „комитни“: могат да стоят на диска, но не и да се качат.
[ -f "$S/reviewed" ] || : > "$S/reviewed"

# Commit-ите, които не са нито качени, нито прегледани.
unapproved() { git rev-list "$@" --not --remotes | grep -vxFf "$S/approved"; }

# От тях и непрегледаните: само те спират нов commit.
unseen() { unapproved "$@" | grep -vxFf "$S/reviewed"; }

msg_hash() { git stripspace | git hash-object --stdin; }

# Какво точно е разрешено: съдържание, родители, автор и съобщение.
describe() {
  git log -1 --no-show-signature --format='tree %T%nparents %P%nauthor %an <%ae>%ncommitter %cn <%ce>' "$1"
  printf 'msg %s\n' "$(git log -1 --no-show-signature --format=%B "$1" | msg_hash)"
}

matches_token() { [ -f "$S/commit.ok" ] && [ "$(head -5 "$S/commit.ok")" = "$(describe "$1")" ]; }

ident() { git var "$1" | sed 's/ [0-9]* [-+][0-9]*$//'; }

list_commits() {
  while read -r c; do git log -1 --no-show-signature --format='  %h %s' "$c"; done
}

# Правилата и ключалката се сменят само с „комитни“.
rule_files() {
  grep -E '^(CLAUDE\.md|AGENTS\.md|\.gitignore|\.claude/|aidlc/spaces/[^/]*/memory/|contracts/approved\.txt)'
}

# Какво се качва: съобщенията, авторите, имената и добавените редове на всеки commit.
outgoing() {
  if [ $# -gt 0 ]; then printf '%s\n' "$@"; else git rev-list HEAD --not --remotes; fi
}

case $cmd in
install)
  [ -z "$(git config --get core.hooksPath)" ] || die "core.hooksPath е зададен; ключалката няма да работи."
  src=$(cd "$(dirname "$0")" && pwd)/gate.sh
  mkdir -p "$common/hooks"
  for h in reference-transaction pre-push; do
    f=$common/hooks/$h
    if [ -f "$f" ] && ! grep -q commit-gate.sh "$f"; then die "вече има друг $h в git; нищо не е сменено."; fi
  done
  cp "$src" "$common/hooks/commit-gate.sh" || exit 1
  printf '#!/bin/sh\nexec sh "$(dirname "$0")/commit-gate.sh" reftx "$@"\n' > "$common/hooks/reference-transaction"
  printf '#!/bin/sh\nexec sh "$(dirname "$0")/commit-gate.sh" pre-push "$@"\n' > "$common/hooks/pre-push"
  chmod +x "$common/hooks/commit-gate.sh" "$common/hooks/reference-transaction" "$common/hooks/pre-push"
  say "сложена в git."
  local_settings=$(git rev-parse --show-toplevel)/.claude/settings.local.json
  if [ ! -f "$local_settings" ]; then
    cp "$(dirname "$src")/settings.example.json" "$local_settings" && say "сложена в Claude Code."
  elif ! grep -q 'gate.sh.* on-prompt' "$local_settings"; then
    say "добави hooks от settings.example.json в .claude/settings.local.json, иначе „комитни“ не се чува."
  fi
  ;;

status)
  src=$(cd "$(dirname "$0")" && pwd)/gate.sh
  root=$(git rev-parse --show-toplevel)
  ok=1
  for h in reference-transaction pre-push; do
    grep -q commit-gate.sh "$common/hooks/$h" 2>/dev/null || { say "липсва $h"; ok=0; }
  done
  cmp -s "$src" "$common/hooks/commit-gate.sh" || { say "копието в git е старо или липсва"; ok=0; }
  [ -z "$(git config --get core.hooksPath)" ] || { say "core.hooksPath я изключва"; ok=0; }
  grep -q 'gate.sh.* on-prompt' "$root/.claude/settings.local.json" 2>/dev/null || { say "Claude Code не слуша за „комитни“"; ok=0; }
  [ $ok = 1 ] && say "работи"
  [ -f "$S/commit.wait" ] && say "commit чака „комитни“"
  [ -f "$S/commit.ok" ] && say "има разрешен commit"
  [ -f "$S/push.wait" ] && say "push чака „пушни“"
  [ -f "$S/push.ok" ] && say "има разрешен push"
  [ $ok = 1 ]
  ;;

prepare)
  rm -f "$S/commit.wait" "$S/commit.ok" "$S/amend" "$S/without-word"
  case ${1:-} in
  --from)
    c=$(git rev-parse --verify "${2:?липсва commit}^{commit}") || exit 1
    describe "$c" > "$S/new" || exit 1
    git log -1 --no-show-signature --format=%B "$c" | git stripspace > "$S/message"
    parents=$(git log -1 --no-show-signature --format=%P "$c")
    ;;
  ''|--amend)
    git stripspace > "$S/message"
    [ -s "$S/message" ] || die "липсва съобщение на stdin."
    tree=$(git write-tree) || exit 1
    if [ "${1:-}" = --amend ]; then
      parents=$(git log -1 --no-show-signature --format=%P HEAD)
      author=$(git log -1 --no-show-signature --format='%an <%ae>' HEAD)
      : > "$S/amend"
    else
      parents=$(git rev-parse --verify HEAD) || exit 1
      mh=$(git rev-parse --git-path MERGE_HEAD)
      [ -f "$mh" ] && parents="$parents $(tr '\n' ' ' < "$mh" | sed 's/ *$//')"
      [ "$tree" != "$(git rev-parse 'HEAD^{tree}')" ] || [ -f "$mh" ] || die "няма нищо подготвено (git add)."
      author=$(ident GIT_AUTHOR_IDENT)
    fi
    printf 'tree %s\nparents %s\nauthor %s\ncommitter %s\nmsg %s\n' "$tree" "$parents" "$author" \
      "$(ident GIT_COMMITTER_IDENT)" "$(msg_hash < "$S/message")" > "$S/new"
    ;;
  *) die "непознато: $1" ;;
  esac
  # shellcheck disable=SC2086
  extra=$(unseen $parents)
  [ -n "$extra" ] && printf '%s\n' "$extra" | sed 's/^/oid /' >> "$S/new"
  mv "$S/new" "$S/commit.wait"
  sed -n '1p;3,4p' "$S/commit.wait"
  if [ -n "$extra" ]; then
    say "с него се разрешават и тези непрегледани commit-и; прегледай всеки (git show):"
    printf '%s\n' "$extra" | list_commits
  fi
  say "чака „комитни“ или commit-reviewed."
  ;;

prepare-push)
  rm -f "$S/push.wait" "$S/push.ok"
  remote=${1:-origin}
  ref=$(git rev-parse --symbolic-full-name "${2:-HEAD}")
  case $ref in refs/heads/*|refs/tags/*) ;; *) die "посочи клон или таг." ;; esac
  oid=$(git rev-parse --verify "$ref") || exit 1
  url=$(git remote get-url --push "$remote") || exit 1
  printf '%s %s\n%s %s\n' "$remote" "$ref" "$oid" "$url" > "$S/push.new"
  unapproved "$oid" >> "$S/push.new"
  mv "$S/push.new" "$S/push.wait"
  say "за качване в $remote, $ref:"
  git rev-list "$oid" --not --remotes="$remote" | list_commits
  extra=$(tail -n +3 "$S/push.wait")
  [ -n "$extra" ] && { say "от тях потребителят не е разрешавал:"; printf '%s\n' "$extra" | list_commits; }
  say "чака „пушни“."
  ;;

commit-reviewed)
  [ -f "$S/commit.wait" ] || die "няма прегледано съдържание; първо prepare."
  case $(git symbolic-ref -q HEAD) in
    refs/heads/main|refs/heads/master) die "в main се записва само с „комитни“." ;;
    refs/heads/*) ;;
    *) die "няма клон." ;;
  esac
  grep -q '^oid ' "$S/commit.wait" && die "има непрегледани по-ранни commit-и; чака се „комитни“."
  [ "$(sed -n 's/^tree //p' "$S/commit.wait")" = "$(git write-tree)" ] || die "подготвеното е сменено след прегледа."
  base=HEAD
  [ -f "$S/amend" ] && base=HEAD^
  rules=$(git -c core.quotePath=false diff --cached --no-renames --name-only "$base" | rule_files)
  [ -z "$rules" ] || die "сменя правила; чака се „комитни“: $(printf '%s' "$rules" | tr '\n' ' ')"
  : > "$S/without-word"
  mv "$S/commit.wait" "$S/commit.ok"
  if [ -f "$S/amend" ]; then git commit --amend -F "$S/message"; else git commit -F "$S/message"; fi
  code=$?
  rm -f "$S/commit.ok" "$S/without-word"
  exit $code
  ;;

scan)
  found=0
  for c in $(outgoing "$@"); do
    git -c core.quotePath=false show --no-show-signature --no-ext-diff --no-textconv --no-renames --diff-merges=first-parent -U0 \
      --format='@@msg%n%an <%ae>%n%cn <%ce>%n%B%n@@end' "$c" |
      WORDS=$S/words COMMIT=$(git rev-parse --short "$c") perl "$(dirname "$0")/scan.pl" || found=1
  done
  [ $found = 0 ] && say "няма познати лични данни; прегледът с четене остава."
  exit $found
  ;;

commit)
  [ -f "$S/commit.ok" ] || die "няма разрешение; чака се „комитни“."
  if [ -f "$S/amend" ]; then git commit --amend -F "$S/message"; else git commit -F "$S/message"; fi
  ;;

push)
  [ -f "$S/push.ok" ] || die "няма разрешение; чака се „пушни“."
  read -r remote ref < "$S/push.ok"
  git push "$remote" "$ref:$ref" && rm -f "$S/push.ok"
  ;;

on-prompt)
  if [ ! -f "$S/$word.wait" ]; then say "няма прегледано съдържание, което да чака; нищо не е разрешено."; exit 0; fi
  if [ "$word" = commit ]; then sed -n 's/^oid //p' "$S/commit.wait" >> "$S/approved"
  else tail -n +3 "$S/push.wait" >> "$S/approved"; fi
  mv "$S/$word.wait" "$S/$word.ok"
  say "потребителят разреши прегледания $word. Изпълни gate.sh $word."
  ;;

reftx)
  # prepared: преди клонът да се премести; отказът тук важи и при --no-verify.
  case ${1:-} in prepared|committed) state=$1 ;; *) exit 0 ;; esac
  while read -r _old new ref; do
    case $ref in refs/heads/bolt-*) continue ;; refs/heads/*) ;; *) continue ;; esac
    case $new in ref:*) continue ;; *[!0]*) ;; *) continue ;; esac
    for c in $(unseen "$new"); do
      if matches_token "$c"; then
        list=approved
        [ -f "$S/without-word" ] && list=reviewed
        [ "$state" = committed ] && { echo "$c" >> "$S/$list"; rm -f "$S/commit.ok" "$S/amend"; }
      elif [ "$state" = prepared ]; then
        die "спрян commit $c към ${ref#refs/heads/}: точно това съдържание не е разрешено. Прегледай го със скила commit (prepare --from $c)."
      fi
    done
  done
  exit 0
  ;;

pre-push)
  while read -r _lref loid rref roid; do
    [ -f "$S/push.ok" ] || die "спрян push към $rref: няма „пушни“. Ползвай скила commit."
    [ "$(head -2 "$S/push.ok")" = "$(printf '%s %s\n%s %s' "$1" "$rref" "$loid" "$2")" ] ||
      die "спрян push към $rref: разрешеното е друго. Ползвай скила commit."
    [ -z "$(unapproved "$loid")" ] || die "спрян push към $rref: има непрегледани commit-и."
    case $roid in *[!0]*) git merge-base --is-ancestor "$roid" "$loid" 2>/dev/null ||
      die "спрян push към $rref: би презаписал историята в GitHub." ;; esac
  done
  exit 0
  ;;

*) die "непозната команда: $cmd" ;;
esac
