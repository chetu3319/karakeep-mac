# Key

Our own button style for the reading surface: a raised key with a solid 2px lip (`key-lip`) that drops flat when pressed, after Braun's calculator keys.

- Use it only inside content we draw: the detail and reader header, empty states, the sign-in screen, and a sheet whose whole content we draw (Add a link). Everywhere else (toolbars, system sheets, alerts, Settings, menus) use the system button styles, tinted `signal`.
- Provide: a verb-first label in sentence case, an optional SF Symbol, an action.
- `signal` variant (fill `signal`, text `on-signal`, lip `key-lip-signal`): at most one per view.
- Pressed or toggled on: no lip, shifted down 2px. Disabled: also flat, label in `ink-muted`.
- Round keys are for single-glyph actions; give them an accessibility label.
- Keep system behaviour: keyboard focus with the system focus ring, VoiceOver traits, the default and cancel keyboard shortcuts.
- In SwiftUI this is one `ButtonStyle`; pressed state comes from `configuration.isPressed`.
- Order: from the left, the `signal` key first, as under a bookmark's title. The same in a sheet we draw: Save, then Cancel.
- One view has one kind of button: never a Key beside a system pill.
- A value you can change (the list a link goes in) is a small key with `chevron.up.chevron.down` that opens the system menu.
- Don't: use it in a toolbar, add gradients or blur.
