# Selection toolbar

On the Mac only, a small toolbar floats above selected text in a PDF, reader view or live page, because macOS has no system one. On iPad and iPhone, add the same actions to the system edit menu instead (`UIEditMenuInteraction`), and draw no toolbar.

- Mac: the only thing we draw with a soft shadow (`float`), because it floats over the content.
- Left to right: the four highlight colours as round swatches (clicking one highlights at once), Note, then the AI actions under a `violet-ink` `AI` kicker: Explain and Ask….
- On an existing highlight the chosen colour is ringed in `ink`, and a Delete key appears after Note.
- The right-click menu on a selection offers the same actions, as a system context menu.
- Provide: the selection, the existing highlight if any.
- Don't: add a second row; put the AI answer inside the toolbar (it opens below it).
