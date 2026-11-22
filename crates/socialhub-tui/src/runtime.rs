//! Terminal lifecycle and the event loop: raw mode + alternate screen behind an RAII guard and
//! a panic hook, redraw only when something changed, replies from the core actor (or the demo
//! backend) applied between input events.
use crate::{
    app::{Effect, Ui},
    demo::Demo,
    model, view,
    worker::{self, Job},
};
use anyhow::Result;
use crossterm::{
    event::{self, DisableBracketedPaste, EnableBracketedPaste, Event},
    execute,
    terminal::{self, EnterAlternateScreen, LeaveAlternateScreen},
};
use ratatui::{backend::CrosstermBackend, Terminal};
use std::{io, time::Duration};

struct Guard;
impl Guard {
    fn enter() -> Result<Self> {
        terminal::enable_raw_mode()?;
        execute!(io::stdout(), EnterAlternateScreen, EnableBracketedPaste)?;
        Ok(Self)
    }
}
impl Drop for Guard {
    fn drop(&mut self) {
        restore();
    }
}
fn restore() {
    let _ = terminal::disable_raw_mode();
    let _ = execute!(
        io::stdout(),
        DisableBracketedPaste,
        LeaveAlternateScreen,
        crossterm::cursor::Show
    );
}

pub enum Backend {
    Core(worker::Handle),
    Demo(Box<Demo>),
}

pub fn run(mut ui: Ui, mut backend: Backend) -> Result<()> {
    let hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        restore();
        hook(info);
    }));
    let _guard = Guard::enter()?;
    let mut terminal = Terminal::new(CrosstermBackend::new(io::stdout()))?;
    terminal.clear()?;
    let epoch = 1u64;
    let mut queue: Vec<Effect> = vec![Effect::Job(Job::Init)];
    let mut dirty = true;
    'app: loop {
        // Carry out effects.
        while !queue.is_empty() {
            for effect in std::mem::take(&mut queue) {
                match effect {
                    Effect::Quit => break 'app,
                    Effect::Job(job) => match &mut backend {
                        Backend::Core(h) => h.send(epoch, job),
                        Backend::Demo(d) => {
                            for reply in d.handle(job) {
                                queue.extend(ui.apply(reply));
                            }
                            dirty = true;
                        }
                    },
                }
            }
        }
        if dirty {
            terminal.draw(|f| view::draw(&mut ui, f))?;
            dirty = false;
        }
        if event::poll(Duration::from_millis(50))? {
            // Drain everything that is ready before redrawing (fast typing, pastes, resizes).
            loop {
                match event::read()? {
                    Event::Key(key) => queue.extend(ui.key(key)),
                    Event::Paste(text) => queue.extend(ui.paste(&text)),
                    Event::Resize(..) => {}
                    _ => {}
                }
                dirty = true;
                if !event::poll(Duration::ZERO)? {
                    break;
                }
            }
        }
        if let Backend::Core(h) = &backend {
            while let Ok((e, reply)) = h.rx.try_recv() {
                if e == epoch {
                    queue.extend(ui.apply(reply));
                    dirty = true;
                }
            }
        }
        let now = model::now_unix();
        if now != ui.now {
            queue.extend(ui.tick(now));
            dirty = true;
        }
    }
    drop(terminal);
    Ok(())
}
