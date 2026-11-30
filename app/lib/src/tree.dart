// Helpers for the FGU tree encoding (see docs/protocol.md):
// an intermediate node is a Map of children; a value node is [type, value].

bool isLeaf(Object? v) => v is List && v.length == 2 && v[0] is String;

List<String> splitPath(String path) =>
    path.split('.').where((p) => p.isNotEmpty).toList();

String joinPath(String base, String rel) {
  if (rel.isEmpty) return base;
  if (base.isEmpty) return rel;
  return '$base.$rel';
}

bool isUnder(String path, String prefix) =>
    path == prefix || path.startsWith('$prefix.');

/// Empty lists arrive for empty nodes (Lua can't tell {} from []).
Object? normalize(Object? v) {
  if (v is List && v.isEmpty) return <String, dynamic>{};
  if (v is Map) {
    return <String, dynamic>{
      for (final e in v.entries) e.key.toString(): normalize(e.value)
    };
  }
  return v;
}

Object? getNode(Object? root, String path) {
  Object? node = root;
  for (final part in splitPath(path)) {
    if (node is! Map || !node.containsKey(part)) return null;
    node = node[part];
  }
  return node;
}

/// Children of an intermediate node (empty if missing or a value node).
Map<String, dynamic> childrenOf(Object? node) =>
    node is Map<String, dynamic> ? node : const {};

Object? leafValue(Object? node) => isLeaf(node) ? (node as List)[1] : null;

String leafType(Object? node) => isLeaf(node) ? (node as List)[0] as String : '';

Object? valueAt(Object? root, String path) => leafValue(getNode(root, path));

num? numAt(Object? root, String path) {
  final v = valueAt(root, path);
  return v is num ? v : null;
}

String textAt(Object? root, String path) {
  final v = valueAt(root, path);
  if (v == null) return '';
  if (v is List) return v.join(', ');
  return v.toString();
}

/// Sets a value inside a mutable tree, creating intermediate maps.
void putNode(Map<String, dynamic> root, String path, Object? value) {
  final parts = splitPath(path);
  if (parts.isEmpty) return;
  var node = root;
  for (final part in parts.sublist(0, parts.length - 1)) {
    final child = node[part];
    if (child is Map<String, dynamic>) {
      node = child;
    } else {
      final created = <String, dynamic>{};
      node[part] = created;
      node = created;
    }
  }
  node[parts.last] = normalize(value);
}

void deleteNode(Map<String, dynamic> root, String path) {
  final parts = splitPath(path);
  if (parts.isEmpty) return;
  final parent = parts.length == 1
      ? root
      : getNode(root, parts.sublist(0, parts.length - 1).join('.'));
  if (parent is Map) parent.remove(parts.last);
}

/// "{node}" / "{key}" placeholders in layout-pack actions.
Map<String, dynamic> fillTemplate(
    Map<String, dynamic> template, Map<String, String> vars) {
  String sub(String s) {
    var out = s;
    vars.forEach((k, v) => out = out.replaceAll('{$k}', v));
    return out;
  }

  return {
    for (final e in template.entries)
      e.key: e.value is String ? sub(e.value as String) : e.value
  };
}
