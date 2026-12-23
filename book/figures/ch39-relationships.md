# Chapter 39 — source discovery

`ch39-trees.dot` and its rendered PNG show these four new relationships from
`src/common/model.ly`. Each row denotes one many-child binding. The second
role is the child's maintained backlink, not another edge.

| Parent and role | Child and role | Policy |
|---|---|---|
| ModuleDiscovery:trees | SourceTree:work | LinkedList owns |
| SourceTree:dependencies | SourceBinding:origin | DoublyLinkedList owns |
| SourceTree:clients | SourceBinding:target | DoublyLinkedList owns |
| SourceTree:modules | SourceModule:tree | LinkedList refs |

RootInput is value data. The existing directory index and compilation's
ownership of modules are unchanged, not repeated in this figure.
