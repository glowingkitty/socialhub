//! The look of every email, in one place (approved by the owner, 24 Dec 2026). The product name
//! is `SOCIALHUB_PRODUCT_NAME` and the sender address `SOCIALHUB_SMTP_FROM`; the logo is the
//! product name's first letter drawn with table cells, so a rename changes every email.

/// Colours; the ones that exist as design tokens are compared with `tokens.css` in the tests.
pub struct Palette {
    pub page: &'static str,
    pub card: &'static str,
    pub text: &'static str,
    pub muted: &'static str,
    pub accent: &'static str,
    pub accent_soft: &'static str,
    pub on_accent: &'static str,
    pub border: &'static str,
}

pub const LIGHT: Palette = Palette {
    page: "#f3ede3",
    card: "#fffdf8",
    text: "#253b32",
    muted: "#666b61",
    accent: "#ae5136",
    accent_soft: "#f2dfd2",
    on_accent: "#fffdf8",
    border: "#e4dbcb",
};

pub const DARK: Palette = Palette {
    page: "#17100d",
    card: "#241b17",
    text: "#fff1e7",
    muted: "#d4bfb0",
    accent: "#f6b18e",
    accent_soft: "#4a2c20",
    on_accent: "#24140d",
    border: "#8c7464",
};

/// The app icon's colours (the same in light and dark).
pub const LOGO_GROUND: &str = "#ae5136";
pub const LOGO_DISC: &str = "#fffdf8";

pub const FONT: &str =
    "'Lexend Deca',-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";

/// The live legal pages of the web app.
pub const IMPRINT: &str = "/legal/imprint";
pub const PRIVACY: &str = "/legal/privacy";

/// Lexend Deca (SIL OFL 1.1), Latin letters only, sent inside the email: nothing is loaded
/// from a server. Mail apps that ignore it use the system font.
pub const FONTS: [(u16, &[u8]); 3] = [
    (
        400,
        include_bytes!("../../assets/email/LexendDeca-Regular.woff2"),
    ),
    (
        600,
        include_bytes!("../../assets/email/LexendDeca-SemiBold.woff2"),
    ),
    (
        700,
        include_bytes!("../../assets/email/LexendDeca-Bold.woff2"),
    ),
];

/// The letter in the logo.
pub fn letter(product: &str) -> String {
    product
        .trim()
        .chars()
        .next()
        .map(|c| c.to_uppercase().collect())
        .unwrap_or_default()
}
