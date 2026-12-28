/// Елемент от XML, както го показва `aapt2 dump xmltree`.
class XmlNode {
  XmlNode(this.name);

  final String name;
  final attributes = <String, String>{};
  final children = <XmlNode>[];

  /// Стойност по име без представката `android:`.
  String? operator [](String name) => attributes[name];
}

final _line = RegExp(r'^( *)(E|A): (.*)$');
final _attribute = RegExp(r'^(?:\S*:)?([\w-]+)(?:\(0x[0-9a-f]+\))?=(.*)$');

/// Чете изхода на `aapt2 dump xmltree`; вложеността е по отстъпа.
XmlNode parseXmlTree(String text) {
  final open = <(int, XmlNode)>[];
  XmlNode? root;
  for (final line in text.split('\n')) {
    final match = _line.firstMatch(line.trimRight());
    if (match == null) continue;
    final indent = match[1]!.length;
    if (match[2] == 'E') {
      final node = XmlNode(match[3]!.split(' ').first);
      while (open.isNotEmpty && open.last.$1 >= indent) {
        open.removeLast();
      }
      if (open.isEmpty) {
        root ??= node;
      } else {
        open.last.$2.children.add(node);
      }
      open.add((indent, node));
    } else if (_attribute.firstMatch(match[3]!) case final found?) {
      final value = found[2]!;
      open.last.$2.attributes[found[1]!] = value.startsWith('"')
          ? value.substring(1, value.indexOf('"', 1))
          : value.split(' ').first;
    }
  }
  if (root == null) throw const FormatException('Няма нито един елемент.');
  return root;
}
