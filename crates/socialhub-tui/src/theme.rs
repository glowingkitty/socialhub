//! The web app's palettes (`frontend/src/lib/styles.css`, `themes.css`) as terminal colours.
//! Truecolor when the terminal says so (`COLORTERM=truecolor|24bit`), otherwise the nearest
//! xterm-256 colours; `NO_COLOR` turns colour off and keeps bold/reverse for emphasis.
use ratatui::style::{Color, Modifier, Style};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PaletteName {
    Terracotta,
    Lagoon,
    Orchid,
}
impl PaletteName {
    pub const ALL: [PaletteName; 3] = [Self::Terracotta, Self::Lagoon, Self::Orchid];
    pub fn parse(value: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|p| p.id() == value)
    }
    pub fn id(self) -> &'static str {
        match self {
            Self::Terracotta => "terracotta",
            Self::Lagoon => "lagoon",
            Self::Orchid => "orchid",
        }
    }
    pub fn label(self) -> &'static str {
        match self {
            Self::Terracotta => "Terracotta",
            Self::Lagoon => "Lagoon",
            Self::Orchid => "Orchid",
        }
    }
    pub fn next(self) -> Self {
        match self {
            Self::Terracotta => Self::Lagoon,
            Self::Lagoon => Self::Orchid,
            Self::Orchid => Self::Terracotta,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ColorMode {
    TrueColor,
    Indexed,
    None,
}
impl ColorMode {
    pub fn detect() -> Self {
        if std::env::var_os("NO_COLOR").is_some_and(|v| !v.is_empty()) {
            return Self::None;
        }
        match std::env::var("COLORTERM").as_deref() {
            Ok("truecolor" | "24bit") => Self::TrueColor,
            _ => Self::Indexed,
        }
    }
}

/// CSS custom properties of one palette/theme pair, as RGB.
#[derive(Clone, Copy, Debug)]
struct Tokens {
    page: u32,
    surface: u32,
    surface_strong: u32,
    surface_soft: u32,
    ink: u32,
    muted: u32,
    line: u32,
    inverse: u32,
    accent: u32,
    accent_soft: u32,
    success: u32,
    error: u32,
}

fn tokens(palette: PaletteName, dark: bool) -> Tokens {
    match (palette, dark) {
        (PaletteName::Terracotta, false) => Tokens {
            page: 0xfcf8f1,
            surface: 0xfffdf8,
            surface_strong: 0xeee6d9,
            surface_soft: 0xf3ede3,
            ink: 0x253b32,
            muted: 0x74796e,
            line: 0xe6ddce,
            inverse: 0xfffdf8,
            accent: 0xae5136,
            accent_soft: 0xf2dfd2,
            success: 0x527d58,
            error: 0xb3261e,
        },
        (PaletteName::Lagoon, false) => Tokens {
            page: 0xf2f9f8,
            surface: 0xfdffff,
            surface_strong: 0xdbecee,
            surface_soft: 0xe7f2f1,
            ink: 0x173c44,
            muted: 0x648087,
            line: 0xd4e5e5,
            inverse: 0xffffff,
            accent: 0x167b80,
            accent_soft: 0xd0ece8,
            success: 0x197b68,
            error: 0xb3261e,
        },
        (PaletteName::Orchid, false) => Tokens {
            page: 0xfaf5fc,
            surface: 0xfffcff,
            surface_strong: 0xe9dfef,
            surface_soft: 0xf2eaf6,
            ink: 0x44334d,
            muted: 0x8c7895,
            line: 0xe8dbef,
            inverse: 0xffffff,
            accent: 0x8253a3,
            accent_soft: 0xeddbf4,
            success: 0x607e68,
            error: 0xb3261e,
        },
        (PaletteName::Terracotta, true) => Tokens {
            page: 0x15100e,
            surface: 0x241b17,
            surface_strong: 0x35271f,
            surface_soft: 0x201814,
            ink: 0xfff1e7,
            muted: 0xd4bfb0,
            line: 0x8c7464,
            inverse: 0x24130a,
            accent: 0xf6b18e,
            accent_soft: 0x4a2c20,
            success: 0x9bd5a9,
            error: 0xffb3ac,
        },
        (PaletteName::Lagoon, true) => Tokens {
            page: 0x0b1719,
            surface: 0x14272b,
            surface_strong: 0x203b40,
            surface_soft: 0x102125,
            ink: 0xe4fcf8,
            muted: 0xb0d3d2,
            line: 0x628f94,
            inverse: 0x082225,
            accent: 0x74d8cf,
            accent_soft: 0x174b4d,
            success: 0x9bdabb,
            error: 0xffb3ac,
        },
        (PaletteName::Orchid, true) => Tokens {
            page: 0x17101f,
            surface: 0x281d32,
            surface_strong: 0x3a2948,
            surface_soft: 0x211729,
            ink: 0xfaf0ff,
            muted: 0xd4bedf,
            line: 0x9276a5,
            inverse: 0x241332,
            accent: 0xd8b3f5,
            accent_soft: 0x4b2e60,
            success: 0xbbd7b2,
            error: 0xffb3ac,
        },
    }
}

/// Nearest xterm-256 colour (6×6×6 cube or the 24-step grey ramp).
pub fn to_indexed(rgb: u32) -> u8 {
    let (r, g, b) = ((rgb >> 16) as u8, (rgb >> 8) as u8, rgb as u8);
    const STEPS: [u8; 6] = [0, 95, 135, 175, 215, 255];
    let cube = |v: u8| {
        STEPS
            .iter()
            .enumerate()
            .min_by_key(|(_, s)| (**s as i32 - v as i32).abs())
            .map(|(i, _)| i as u8)
            .unwrap_or(0)
    };
    let (cr, cg, cb) = (cube(r), cube(g), cube(b));
    let cube_rgb = (STEPS[cr as usize], STEPS[cg as usize], STEPS[cb as usize]);
    let avg = (r as u32 + g as u32 + b as u32) / 3;
    let grey_index = (((avg as i32 - 8).max(0) / 10).min(23)) as u8;
    let grey = 8 + 10 * grey_index;
    let dist = |(x, y, z): (u8, u8, u8)| {
        let d = |a: u8, b: u8| (a as i32 - b as i32).pow(2);
        d(x, r) + d(y, g) + d(z, b)
    };
    if dist((grey, grey, grey)) < dist(cube_rgb) {
        232 + grey_index
    } else {
        16 + 36 * cr + 6 * cg + cb
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Theme {
    pub palette: PaletteName,
    pub dark: bool,
    pub mode: ColorMode,
    t: Tokens,
}

impl Theme {
    pub fn new(palette: PaletteName, dark: bool, mode: ColorMode) -> Self {
        Self {
            palette,
            dark,
            mode,
            t: tokens(palette, dark),
        }
    }
    fn c(&self, rgb: u32) -> Color {
        match self.mode {
            ColorMode::TrueColor => Color::Rgb((rgb >> 16) as u8, (rgb >> 8) as u8, rgb as u8),
            ColorMode::Indexed => Color::Indexed(to_indexed(rgb)),
            ColorMode::None => Color::Reset,
        }
    }
    fn on(&self, fg: u32, bg: u32) -> Style {
        if self.mode == ColorMode::None {
            return Style::default();
        }
        Style::default().fg(self.c(fg)).bg(self.c(bg))
    }
    /// Page background with body ink.
    pub fn page(&self) -> Style {
        self.on(self.t.ink, self.t.page)
    }
    /// Cards (posts, events, chats).
    pub fn card(&self) -> Style {
        self.on(self.t.ink, self.t.surface)
    }
    pub fn card_border(&self) -> Style {
        self.on(self.t.line, self.t.surface)
    }
    pub fn soft(&self) -> Style {
        self.on(self.t.ink, self.t.surface_soft)
    }
    pub fn strong(&self) -> Style {
        self.on(self.t.ink, self.t.surface_strong)
    }
    /// Small muted text (kickers, times, hints) on the given background style.
    pub fn muted(&self, base: Style) -> Style {
        if self.mode == ColorMode::None {
            return base.add_modifier(Modifier::DIM);
        }
        base.fg(self.c(self.t.muted))
    }
    pub fn accent(&self, base: Style) -> Style {
        if self.mode == ColorMode::None {
            return base.add_modifier(Modifier::BOLD);
        }
        base.fg(self.c(self.t.accent))
    }
    pub fn success(&self, base: Style) -> Style {
        if self.mode == ColorMode::None {
            return base;
        }
        base.fg(self.c(self.t.success))
    }
    pub fn error(&self, base: Style) -> Style {
        if self.mode == ColorMode::None {
            return base.add_modifier(Modifier::BOLD);
        }
        base.fg(self.c(self.t.error))
    }
    /// Filled primary button (`.button.primary`): accent background, inverse ink.
    pub fn primary(&self) -> Style {
        if self.mode == ColorMode::None {
            return Style::default().add_modifier(Modifier::REVERSED | Modifier::BOLD);
        }
        self.on(self.t.inverse, self.t.accent)
            .add_modifier(Modifier::BOLD)
    }
    /// Secondary button / pill (`.pill`, the active bottom-nav item): accent on accent-soft.
    pub fn pill(&self) -> Style {
        if self.mode == ColorMode::None {
            return Style::default().add_modifier(Modifier::REVERSED);
        }
        self.on(self.t.accent, self.t.accent_soft)
            .add_modifier(Modifier::BOLD)
    }
    /// Bottom navigation bar (`--nav-bg`).
    pub fn nav(&self) -> Style {
        self.on(self.t.accent, self.t.surface)
    }
    /// Selected card border.
    pub fn selected_border(&self, base: Style) -> Style {
        if self.mode == ColorMode::None {
            return base.add_modifier(Modifier::BOLD | Modifier::REVERSED);
        }
        base.fg(self.c(self.t.accent)).add_modifier(Modifier::BOLD)
    }
    pub fn line_color(&self) -> Color {
        self.c(self.t.line)
    }
    pub fn accent_color(&self) -> Color {
        self.c(self.t.accent)
    }
    pub fn accent_soft_color(&self) -> Color {
        self.c(self.t.accent_soft)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn indexed_fallback_is_close() {
        assert_eq!(to_indexed(0x000000), 16);
        assert_eq!(to_indexed(0xffffff), 231);
        // Terracotta accent lands on a warm red-orange of the cube.
        let i = to_indexed(0xae5136);
        assert!((16..232).contains(&i), "{i}");
        // Near-white page uses a light colour.
        assert!(to_indexed(0xfcf8f1) >= 230);
    }
    #[test]
    fn palettes_parse() {
        assert_eq!(PaletteName::parse("lagoon"), Some(PaletteName::Lagoon));
        assert_eq!(PaletteName::Orchid.next(), PaletteName::Terracotta);
    }
}
