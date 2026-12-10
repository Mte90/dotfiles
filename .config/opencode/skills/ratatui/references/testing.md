This file is loaded on demand from ../SKILL.md.

# Testing Recipes

> **Rule:** test at the lowest level that can fail. A process-start smoke test does not prove an interactive app works; a full PTY suite for pure state logic is waste.

## The Four Levels

| Level | What it proves | Tool | When required |
|---|---|---|---|
| 1. State / logic | transitions, filtering, selection, error paths | plain `#[test]` | Always — no terminal involved |
| 2. Rendering | layout, clipping, styles, visible states | `TestBackend` (+ insta) | Widget layout and important screens |
| 3. Terminal integration | key input, alternate screen, terminal restore, real resize | VHS golden files / betamax | When levels 1-2 cannot see the behavior |
| 4. Human review | hierarchy, readability, aesthetics | your eyes + debug pane (below) | Before shipping |

ratatui's own docs put it this way: prefer unit-testing widgets directly against the buffer; `TestBackend` is intended for integration tests of the entire UI (source: [docs.rs TestBackend](https://docs.rs/ratatui/latest/ratatui/backend/struct.TestBackend.html), verified against current `ratatui-core` re-export).

## Level 1 — Test State Without a Terminal

**Failure prevented:** UI logic that only ever gets exercised by hand, breaking silently as the app grows.

Keep state transitions out of rendering code so they are plain functions:

```rust
struct TodoList {
    items: Vec<Todo>,
    selected: usize,
}

impl TodoList {
    fn select_next(&mut self) {
        if !self.items.is_empty() {
            self.selected = (self.selected + 1) % self.items.len();
        }
    }
}

#[test]
fn select_next_wraps_around() {
    let mut list = TodoList { items: vec![Todo::new("a"), Todo::new("b")], selected: 1 };
    list.select_next();
    assert_eq!(list.selected, 0);
}

#[test]
fn select_next_on_empty_list_is_noop() {
    let mut list = TodoList { items: vec![], selected: 0 };
    list.select_next();
    assert_eq!(list.selected, 0);
}
```

Always include the empty-collection boundary: wrap-around arithmetic panics or corrupts selection exactly there.

## Level 2 — Rendering with TestBackend

### Targeted assertions first, snapshots second

`assert_buffer_lines` panics with a cell-by-cell diff — a failure tells you *what* changed, not just *that* something did:

```rust
use ratatui::{backend::TestBackend, Terminal, widgets::Paragraph};

#[test]
fn renders_header_row() {
    let mut terminal = Terminal::new(TestBackend::new(20, 3)).unwrap();
    terminal
        .draw(|f| f.render_widget(Paragraph::new("Items (2)"), f.area()))
        .unwrap();
    terminal.backend().assert_buffer_lines([
        "Items (2)           ",
        "                    ",
        "                    ",
    ]);
}
```

Other verified helpers on `TestBackend` (docs.rs, current ratatui): `assert_buffer(Buffer)` (exact buffer equality), `assert_cursor_position(pos)`, `assert_scrollback_empty()`.

### Resize behavior

Responsive layouts break at odd sizes, not at 80x24. Resize the backend, redraw, assert again:

```rust
#[test]
fn layout_survives_narrow_terminal() {
    let mut terminal = Terminal::new(TestBackend::new(80, 24)).unwrap();
    terminal.backend().resize(20, 5);
    terminal.draw(|f| render_app(f, &app)).unwrap();
    terminal.backend().assert_buffer_lines(expected_narrow_lines());
}
```

### Snapshot Testing with Insta

Use insta for whole screens where writing every line by hand adds no information.

```toml
[dev-dependencies]
insta = "1.39"
```

```rust
use insta::assert_snapshot;
use ratatui::{backend::TestBackend, Terminal, widgets::Paragraph};

#[test]
fn test_render_app() {
    let app = App::default();
    let mut terminal = Terminal::new(TestBackend::new(80, 20)).unwrap();
    terminal
        .draw(|frame| frame.render_widget(&app, frame.area()))
        .unwrap();
    assert_snapshot!(terminal.backend());
}
```

Run tests and accept snapshots:
```bash
cargo test
cargo insta review  # Review and accept changes
```

Snapshot meaningful *states* (empty list, selection on last row, error banner), not every frame; `TestBackend` implements `Display` precisely so snapshots stay readable.

## Level 3 — Terminal Integration (VHS / betamax)

**Failure prevented:** alternate-screen and raw-mode bugs — screen not restored on exit or panic, keys arriving with unexpected modifiers, resize events lost — none of which a memory buffer can reproduce.

### VHS golden files

[VHS](https://github.com/charmbracelet/vhs) drives a real terminal from a `.tape` script. Its documented integration-testing mode writes `.txt`/`.ascii` golden files you commit to git; CI fails on any diff:

```elixir
# tests/interaction.tape
Output tests/golden/interaction.ascii
Set TypingSpeed 5ms
Type "cargo run --bin my-tui"
Enter
Wait /Items/
Down
Space
q
```

Requires `ffmpeg` on `PATH`. `Wait /regex/` blocks until text appears (default timeout 15s) — use it instead of fixed sleeps.

### betamax

[betamax](https://github.com/joshka/betamax) — "Rust-first VHS-style terminal capture CLI" (0.4.x, MIT/Apache-2.0) — same capture-as-code idea when you prefer staying in the Rust toolchain. Docs: <https://www.joshka.net/betamax/>

Keep this level small: a launch → interact → quit path, plus one resize path. PTY tests are slow and the first to go flaky; they are tripwires, not a matrix.

## Level 4 — Human Review

Automated checks cannot judge hierarchy, density, or whether the UI *reads* well. Render the app and look at it — including one size you did not design for.

## Debug Widget State

Render debug info for development.

```rust
struct AppState {
    show_debug: bool,
    // your app state
}

fn render(frame: &mut Frame, state: &AppState) {
    let debug_width = u16::from(state.show_debug);
    let [main, debug] = Layout::horizontal([
        Constraint::Fill(1),
        Constraint::Fill(debug_width)
    ]).areas(frame.area());

    frame.render_widget(&state.content, main);

    if state.show_debug {
        let debug_text = Text::from(format!("state: {state:#?}"));
        frame.render_widget(debug_text, debug);
    }
}

// Toggle with a key (e.g., 'd' key)
KeyCode::Char('d') => state.show_debug = !state.show_debug,
```
