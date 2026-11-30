"""A mirror of the FGU database subtrees the extension exports.

Tree encoding (docs/protocol.md): an intermediate node is a dict of children;
a value node is a 2-item list [type, value]. An empty node may arrive as []
(Lua can't tell an empty object from an empty array), which we treat as {}.
"""

from __future__ import annotations

from typing import Any

Tree = dict[str, Any]


def is_leaf(v: Any) -> bool:
    return isinstance(v, list) and len(v) == 2 and isinstance(v[0], str)


def normalize(v: Any) -> Any:
    """Turn empty lists into empty dicts, recursively."""
    if isinstance(v, list):
        if len(v) == 0:
            return {}
        return v
    if isinstance(v, dict):
        return {k: normalize(x) for k, x in v.items()}
    return v


def split(path: str) -> list[str]:
    return [p for p in path.split(".") if p]


class Store:
    def __init__(self) -> None:
        self.root: Tree = {}

    def clear(self) -> None:
        self.root = {}

    def get(self, path: str, default: Any = None) -> Any:
        node: Any = self.root
        for part in split(path):
            if not isinstance(node, dict) or part not in node:
                return default
            node = node[part]
        return node

    def value(self, path: str, default: Any = None) -> Any:
        """The plain value of a value node, or default."""
        v = self.get(path)
        if is_leaf(v):
            return v[1]
        return default

    def put(self, path: str, v: Any) -> None:
        parts = split(path)
        if not parts:
            return
        node = self.root
        for part in parts[:-1]:
            child = node.get(part)
            if not isinstance(child, dict):
                child = {}
                node[part] = child
            node = child
        node[parts[-1]] = normalize(v)

    def ensure(self, path: str) -> None:
        """Create an empty intermediate node unless something is already there."""
        if self.get(path) is None:
            self.put(path, {})

    def delete(self, path: str) -> None:
        parts = split(path)
        if not parts:
            return
        node = self.get(".".join(parts[:-1])) if len(parts) > 1 else self.root
        if isinstance(node, dict):
            node.pop(parts[-1], None)

    def children(self, path: str) -> dict[str, Any]:
        v = self.get(path)
        return v if isinstance(v, dict) else {}


def under(path: str, prefix: str) -> bool:
    """True if path is prefix itself or inside it."""
    return path == prefix or path.startswith(prefix + ".")
