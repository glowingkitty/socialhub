//! Single- and multi-line text input with a character cursor.
use crossterm::event::{KeyCode, KeyEvent, KeyModifiers};

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Input {
    pub value: String,
    /// Cursor position in characters.
    pub cursor: usize,
    pub secret: bool,
}

impl Input {
    pub fn new(value: &str) -> Self {
        Self {
            value: value.into(),
            cursor: value.chars().count(),
            secret: false,
        }
    }
    pub fn secret() -> Self {
        Self {
            secret: true,
            ..Self::default()
        }
    }
    fn byte(&self, char_index: usize) -> usize {
        self.value
            .char_indices()
            .nth(char_index)
            .map(|(i, _)| i)
            .unwrap_or(self.value.len())
    }
    pub fn insert(&mut self, text: &str) {
        let at = self.byte(self.cursor);
        // Strip control characters (except newlines) from pastes.
        let clean: String = text
            .chars()
            .filter(|c| !c.is_control() || *c == '\n')
            .collect();
        self.value.insert_str(at, &clean);
        self.cursor += clean.chars().count();
    }
    pub fn clear(&mut self) {
        self.value.clear();
        self.cursor = 0;
    }
    pub fn take(&mut self) -> String {
        self.cursor = 0;
        std::mem::take(&mut self.value)
    }
    pub fn is_empty(&self) -> bool {
        self.value.trim().is_empty()
    }
    /// Shown text: secrets as bullets.
    pub fn display(&self) -> String {
        if self.secret {
            "•".repeat(self.value.chars().count())
        } else {
            self.value.clone()
        }
    }
    /// Handle an editing key; returns false when the key isn't an editing key.
    pub fn key(&mut self, key: KeyEvent, multiline: bool) -> bool {
        let ctrl = key.modifiers.contains(KeyModifiers::CONTROL);
        let len = self.value.chars().count();
        match key.code {
            KeyCode::Char('u') if ctrl => {
                let at = self.byte(self.cursor);
                self.value.drain(..at);
                self.cursor = 0;
            }
            KeyCode::Char('w') if ctrl => {
                let chars: Vec<char> = self.value.chars().collect();
                let mut start = self.cursor;
                while start > 0 && chars[start - 1] == ' ' {
                    start -= 1;
                }
                while start > 0 && chars[start - 1] != ' ' {
                    start -= 1;
                }
                let (a, b) = (self.byte(start), self.byte(self.cursor));
                self.value.drain(a..b);
                self.cursor = start;
            }
            KeyCode::Char('a') if ctrl => self.cursor = 0,
            KeyCode::Char('e') if ctrl => self.cursor = len,
            KeyCode::Char(c) if !ctrl => self.insert(&c.to_string()),
            KeyCode::Enter
                if multiline
                    && key
                        .modifiers
                        .intersects(KeyModifiers::ALT | KeyModifiers::SHIFT) =>
            {
                self.insert("\n")
            }
            KeyCode::Backspace if self.cursor > 0 => {
                let at = self.byte(self.cursor - 1);
                self.value.remove(at);
                self.cursor -= 1;
            }
            KeyCode::Backspace => {}
            KeyCode::Delete if self.cursor < len => {
                let at = self.byte(self.cursor);
                self.value.remove(at);
            }
            KeyCode::Delete => {}
            KeyCode::Left => self.cursor = self.cursor.saturating_sub(1),
            KeyCode::Right => self.cursor = (self.cursor + 1).min(len),
            KeyCode::Home => self.cursor = 0,
            KeyCode::End => self.cursor = len,
            _ => return false,
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn k(c: KeyCode) -> KeyEvent {
        KeyEvent::new(c, KeyModifiers::NONE)
    }
    #[test]
    fn edits_unicode() {
        let mut i = Input::default();
        for c in "Grüße".chars() {
            i.key(k(KeyCode::Char(c)), false);
        }
        i.key(k(KeyCode::Left), false);
        i.key(k(KeyCode::Backspace), false);
        assert_eq!(i.value, "Grüe");
        i.key(
            KeyEvent::new(KeyCode::Char('w'), KeyModifiers::CONTROL),
            false,
        );
        assert_eq!(i.value, "e");
        i.insert("a\u{7}b");
        assert_eq!(i.value, "abe");
    }
    #[test]
    fn secrets_are_masked() {
        let mut i = Input::secret();
        i.insert("hunter2");
        assert_eq!(i.display(), "•••••••");
    }
}
