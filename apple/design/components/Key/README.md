# Key

Our own button style for the reading surface: a raised key with a solid 2px lip (`key-lip`) that drops flat when pressed, after Braun's calculator keys.

- Use it only inside content we draw: the detail and reader header, empty states, the sign-in screen. Everywhere else (toolbars, sheets, alerts, Settings, menus) use the system button styles, tinted `signal`.
- Provide: a verb-first label in sentence case, an optional SF Symbol, an action.
- `signal` variant (fill `signal`, text `on-signal`, lip `key-lip-signal`): at most one per view.
- Pressed or toggled on: no lip, shifted down 2px. Disabled: also flat, label in `ink-muted`.
- Round keys are for single-glyph actions; give them an accessibility label.
- Keep system behaviour: keyboard focus with the system focus ring, VoiceOver traits, the default and cancel keyboard shortcuts.
- In SwiftUI this is one `ButtonStyle`; pressed state comes from `configuration.isPressed`.
- Don't: use it in a toolbar or a sheet's buttons, add gradients or blur.
