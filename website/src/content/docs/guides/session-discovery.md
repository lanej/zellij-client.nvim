---
title: Session discovery
description: Choose a resolver and verify the active pane before moving focus.
---

For navigation, call `require("zellij").current()` once during editor setup. The default resolver checks that `ZELLIJ_SESSION_ID` matches the basename of `ZELLIJ_SOCKET_PATH`, then validates socket type and ownership. It repeats these checks on recovery without launching a process. If both variables are absent, it uses `zellij-context socket` for older sessions. A partial or invalid pair fails closed. You can also supply a [custom resolver](../../reference/client/).

For raw requests, pass a resolved identity `{ path, device, inode }` to `require("zellij").new(identity)`. Each request validates the socket before sending bytes.

## A socket directory is not a session identity

The pinned runtime maps session names through its session index. Do not assume the session name is the socket filename, and do not choose the first socket in a directory. Your resolver must identify the intended session and retain its socket identity.

If you use a custom socket directory, retain that configuration when resolving the session. Falling back to an unrelated default directory cannot establish ownership of the custom server.

## Focus ownership

[My dotfiles](https://github.com/lanej/dotfiles) use Navigator for editor splits and call `client:move_focus()` at the boundary. The server verifies the source terminal, active tab, fullscreen state and sole attached client immediately before moving focus. A stale socket or failed connection can trigger one resolution before sending. Losing the reply after writing leaves the outcome unknown. The client never resends that move.
