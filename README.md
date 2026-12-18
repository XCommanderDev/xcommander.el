<img src="etc/logo/xcommander-160.png" alt="" width="80" align="right">

# XCommander

Make Emacs, Doom Emacs included, a first-class Swift IDE.

XCommander is an Emacs package for writing Swift: Swift packages and Xcode
projects, built, run, tested and debugged without leaving the editor. It
builds on what Apple already ships, like SourceKit-LSP, xcodebuild, simctl
and lldb-dap, and on what Emacs does best. Xcode stays around for what
only it does well, like SwiftUI previews and signing.

It has two parts:

- **The Emacs package**, this repository, in Emacs Lisp: the commands, the
  menus and the buffers you work in.
- **[`xcmdr`](https://github.com/XCommanderDev/xcmdr)**, a small server
  written in Swift. Emacs starts it and talks to it over JSON-RPC. It does
  what Emacs Lisp can't do well, like reading the Xcode project model and
  serving it to SourceKit-LSP, and following builds, tests and logs.

## Status

In development, and not ready for use yet. It needs Emacs 29.1 or later,
macOS and Xcode.

XCommander used to be [a macOS app on top of Xcode](https://github.com/XCommanderDev/XCommander).
That app is parked; this package is where the work goes on.

## License

MIT.
