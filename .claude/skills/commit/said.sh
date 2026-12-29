#!/bin/sh
# Показва новия свободен текст в дневника на решенията: думите на потребителя и
# откъсите от разговора. Само чете. Без commit-и гледа всичко, което чака качване.
[ $# -gt 0 ] || set -- $(git rev-list HEAD --not --remotes)
for c in "$@"; do
  git show --no-show-signature --no-ext-diff --format= -U0 "$c" -- 'aidlc/**/audit/*.md'
done | perl -ne '
  next unless s/^\+(?:- )?\*\*(Person Reply|Reply|Message|Feedback|Picked|Details|Question|Options|Decision|Reason|User Input|Request|Open Questions?|Conductor Summary|Summary|Error|Command)\*\*:\s*//;
  my $field = $1; chomp;
  print "$field: $_\n" if length && !$seen{$_}++;'
