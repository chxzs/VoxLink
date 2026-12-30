import AppKit
let choices=InputDevices.list(selection:"")
let ids=choices.choices.map(\.id)
precondition(!ids.isEmpty && Set(ids).count == ids.count)
precondition(!choices.accepts("nonexistent-device"))
for id in ids { precondition(choices.accepts(id)) }
for name in ["mic","laptopcomputer","lock","checkmark.shield","power","arrow.triangle.2.circlepath","arrow.left.arrow.right"] {
  precondition(NSImage(systemSymbolName:name,accessibilityDescription:nil) != nil)
}
print("Available input count",ids.count,"default available",choices.accepts(""),"built-in",choices.choices.contains{$0.name.contains("MacBook")},"EarPods",choices.choices.contains{$0.name.contains("EarPods")})
