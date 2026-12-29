# Познати лични данни в един commit. Показва вида, файла и реда, никога самото.
use strict; use warnings; use utf8;
binmode STDIN, ':encoding(UTF-8)'; binmode STDOUT, ':encoding(UTF-8)';

my %kinds = (
  'имейл' => qr/\b[\w.+-]+@(?!\d(?:\.\d)?x\.png\b)(?!(?:users\.noreply\.github|noreply\.github|example|anthropic)\.(?:com|org|net)\b)[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}\b/i,
  'телефон' => qr/(?<![\w.+-])(?:\+\d{1,3}[ -]?\d{2,4}(?:[ -]?\d{2,4}){2,3}|0(?:8[789]|2|[3-9]\d)[ -]?\d{3}[ -]?\d{3,4})(?![\w.-])/,
  'IP адрес' => qr/(?<![\d.])(?!127\.|0\.0\.0\.0|10\.0\.2\.|255\.)(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?![\d.])/,
  'MAC адрес' => qr/\b(?!00:00:00:00:00:00)(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b/i,
  'път от личен компютър' => qr{(?:[a-z]:[\\/]{1,2}Users[\\/]{1,2}|/[a-z]/Users/|/Users/|/home/)(?!runner\b)(?!kambanka[\\/]{1,2}dev[\\/]{1,2}kambanka\b)[\w.-]+}i,
  'частен ключ' => qr/-----BEGIN [A-Z ]*PRIVATE KEY-----/,
  'ключ за достъп' => qr/\b(?:AKIA|ASIA)[0-9A-Z]{16}\b|\bgh[pousr]_\w{36}|\bgithub_pat_\w{50}|\bAIza[\w-]{35}|\bsk-[\w-]{32}/,
  'координати' => qr/\b\d{1,2}\.\d{5,},\s*\d{1,3}\.\d{5,}\b/,
  'ЕГН или друг 10-цифрен номер' => qr/(?<![\w.])\d{2}(?:[024][1-9]|[135][0-2])(?:0[1-9]|[12]\d|3[01])\d{4}(?![\w.])/,
);
# Собствен списък с думи извън репото, по една на ред.
if (open my $words, '<:encoding(UTF-8)', $ENV{WORDS} // '') {
  chomp(my @words = grep { /\S/ } <$words>);
  $kinds{'дума от личния списък'} = qr/@{[join '|', map { quotemeta } @words]}/i if @words;
}

my ($file, $line, $header, %found) = ('съобщение', 0, 0);
sub check { my ($text, $where) = @_; for (keys %kinds) { $found{"$where: $_"}++ if $text =~ $kinds{$_}; } }
while (<STDIN>) {
  chomp;
  if (/^\@\@msg$/) { $header = 1; next }
  if (/^\@\@end$/ && $header) { $header = 0; next }
  if ($header) { check($_, 'съобщение или автор'); next }
  if (/^diff --git /) { $line = -1; next }
  if ($line < 0 && m{^\+\+\+ (?:"?b/)?(.*?)"?$}) { $file = $1; check($file, "име на файл $file"); next }
  if (m{^Binary files .* and (?:"?b/)?(.*?)"? differ$}) { $found{"$1: не е текст; отвори го"}++; next }
  if (/^\@\@ -\S+ \+(\d+)/) { $line = $1; next }
  if ($line >= 0 && s/^\+//) { check($_, "$file:$line"); $line++ }
}
print "$ENV{COMMIT} $_\n" for sort keys %found;
exit(%found ? 1 : 0);
