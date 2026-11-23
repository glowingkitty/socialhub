//! Rendering. Mirrors the web app's layout: top bar (settings/search left, profile right),
//! grouped card lists with "kicker + city" headings, a list/detail split on wide terminals,
//! the bottom navigation pill with the add (+) button, and modal sheets.
use crate::{
    app::{AuthMode, Detail, Focus, Overlay, PostSort, Section, Ui, AUDIENCES, CONTACT_SUBMIT_ROW},
    model::{self, initials, Relation},
    theme::Theme,
};
use ratatui::{
    buffer::Buffer,
    layout::{Constraint, Layout, Position, Rect},
    style::{Modifier, Style},
    text::{Line, Span},
    widgets::{Block, BorderType, Borders, Clear, Paragraph, Widget},
    Frame,
};
use unicode_width::{UnicodeWidthChar, UnicodeWidthStr};

pub const MIN_W: u16 = 40;
pub const MIN_H: u16 = 14;
/// From this width a selected item opens beside the list (web: persistent detail pane).
pub const SPLIT_W: u16 = 100;
const DEBUG_W: u16 = 46;
const NAV_ICONS: [&str; 5] = ["☺", "◍", "▦", "⚲", "✉"];

// ----- text helpers -------------------------------------------------------------------------

pub fn width(s: &str) -> usize {
    UnicodeWidthStr::width(s)
}

/// Truncate to `max` columns with an ellipsis.
pub fn truncate(s: &str, max: usize) -> String {
    if width(s) <= max {
        return s.to_string();
    }
    let mut out = String::new();
    let mut w = 0;
    for c in s.chars() {
        let cw = c.width().unwrap_or(0);
        if w + cw + 1 > max {
            break;
        }
        out.push(c);
        w += cw;
    }
    out.push('…');
    out
}

/// Greedy word wrap by display width; hard-breaks words longer than a line.
pub fn wrap(text: &str, max: usize) -> Vec<String> {
    let max = max.max(1);
    let mut lines = vec![];
    for para in text.split('\n') {
        let mut line = String::new();
        let mut w = 0;
        for word in para.split(' ') {
            let ww = width(word);
            if w > 0 && w + 1 + ww > max {
                lines.push(std::mem::take(&mut line));
                w = 0;
            }
            if ww > max {
                for c in word.chars() {
                    let cw = c.width().unwrap_or(0);
                    if w + cw > max {
                        lines.push(std::mem::take(&mut line));
                        w = 0;
                    }
                    line.push(c);
                    w += cw;
                }
                continue;
            }
            if w > 0 {
                line.push(' ');
                w += 1;
            }
            line.push_str(word);
            w += ww;
        }
        lines.push(line);
    }
    lines
}

fn fill(buf: &mut Buffer, area: Rect, style: Style) {
    buf.set_style(area, style);
    for y in area.top()..area.bottom() {
        for x in area.left()..area.right() {
            if let Some(cell) = buf.cell_mut(Position::new(x, y)) {
                cell.set_symbol(" ");
            }
        }
    }
}

fn centered(area: Rect, w: u16, h: u16) -> Rect {
    let w = w.min(area.width);
    let h = h.min(area.height);
    Rect::new(
        area.x + (area.width - w) / 2,
        area.y + (area.height - h) / 2,
        w,
        h,
    )
}

fn card_block(theme: &Theme, selected: bool) -> Block<'static> {
    Block::default()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .style(theme.card())
        .border_style(if selected {
            theme.selected_border(theme.card())
        } else {
            theme.card_border()
        })
}

fn button<'a>(theme: &Theme, label: &str, primary: bool, focused: bool) -> Span<'a> {
    let style = if primary {
        theme.primary()
    } else {
        theme.pill()
    };
    let style = if focused {
        style.add_modifier(Modifier::UNDERLINED | Modifier::BOLD)
    } else {
        style
    };
    Span::styled(format!(" {label} "), style)
}

// ----- entry point ----------------------------------------------------------------------------

pub fn draw(ui: &mut Ui, frame: &mut Frame) {
    let area = frame.area();
    let theme = ui.theme;
    fill(frame.buffer_mut(), area, theme.page());
    if area.width < MIN_W || area.height < MIN_H {
        let msg = Paragraph::new(vec![
            Line::from("Resize the terminal"),
            Line::from(format!("(at least {MIN_W}×{MIN_H})")),
        ])
        .style(theme.page());
        frame.render_widget(msg, centered(area, 24, 2));
        return;
    }
    if !ui.signed_in {
        draw_auth(ui, frame, area);
        return;
    }
    let [top, body, nav, status] = Layout::vertical([
        Constraint::Length(1),
        Constraint::Min(4),
        Constraint::Length(3),
        Constraint::Length(1),
    ])
    .areas(area);
    draw_top(ui, frame, top);
    let body = if ui.debug && body.width >= DEBUG_W + 40 {
        let [main, debug] =
            Layout::horizontal([Constraint::Min(40), Constraint::Length(DEBUG_W)]).areas(body);
        draw_debug(ui, frame, debug);
        main
    } else {
        body
    };
    let body = Rect {
        y: body.y + 1,
        height: body.height.saturating_sub(1),
        ..body
    };
    ui.wide = body.width >= SPLIT_W;
    match (&ui.detail, ui.wide) {
        (Some(_), true) => {
            let list_w = (body.width * 2 / 5).max(36);
            let [list, detail] =
                Layout::horizontal([Constraint::Length(list_w), Constraint::Min(30)]).areas(body);
            draw_list(ui, frame, list);
            draw_detail(
                ui,
                frame,
                Rect {
                    x: detail.x + 1,
                    width: detail.width.saturating_sub(2),
                    ..detail
                },
            );
        }
        (Some(_), false) => draw_detail(ui, frame, body),
        (None, _) => draw_list(ui, frame, body),
    }
    draw_nav(ui, frame, nav);
    draw_status(ui, frame, status);
    if ui.debug && ui.detail.is_none() && area.width < DEBUG_W + 40 {
        let r = centered(
            area,
            area.width.saturating_sub(4),
            area.height.saturating_sub(6),
        );
        draw_debug(ui, frame, r);
    }
    if let Some(overlay) = ui.overlay.clone() {
        draw_overlay(ui, frame, area, &overlay);
    }
}

fn draw_top(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let left = Line::from(vec![
        Span::styled(" ⚙ ", t.accent(t.page())),
        Span::styled(" ⌕ ", t.accent(t.page())),
        Span::styled(
            match (&ui.filter, ui.filter_editing) {
                (Some(f), true) => format!(" Search: {}▏", f.value),
                (Some(f), false) => format!(" Filter: {}  (Esc clears)", f.value),
                _ => " / search".to_string(),
            },
            t.muted(t.page()),
        ),
    ]);
    frame.render_widget(Paragraph::new(left).style(t.page()), area);
    let busy = if ui.pending_jobs > 0 { "◌ " } else { "" };
    let right = format!("{busy}⇪  @{} ({}) ", ui.username, initials(&ui.username));
    let w = width(&right) as u16;
    if area.width > w + 20 {
        let r = Rect::new(area.right() - w, area.y, w, 1);
        frame.render_widget(Paragraph::new(Span::styled(right, t.accent(t.page()))), r);
    }
}

fn draw_nav(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let compact = area.width < 64;
    let mut spans = vec![Span::styled(" ", t.nav())];
    for (i, s) in Section::ALL.iter().enumerate() {
        let label = if compact {
            format!("{} {}", i + 1, NAV_ICONS[i])
        } else {
            format!("{} {}", NAV_ICONS[i], s.label())
        };
        let style = if *s == ui.section { t.pill() } else { t.nav() };
        spans.push(Span::styled(format!(" {label} "), style));
        spans.push(Span::styled(" ", t.nav()));
    }
    let line = Line::from(spans);
    let w = line.width() as u16 + 2;
    let pill = centered(area, w, 3);
    let block = Block::default()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .style(t.nav())
        .border_style(t.card_border());
    frame.render_widget(Paragraph::new(line).block(block), pill);
    // The add button (web: floating + at the bottom right).
    if area.width >= w + 12 {
        let fab = Rect::new(area.right() - 7, area.y + 1, 5, 1);
        frame.render_widget(Paragraph::new(Span::styled("  +  ", t.primary())), fab);
    }
}

fn draw_status(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let hint = match (ui.section, &ui.detail, ui.focus) {
        (_, _, Focus::Composer) => "Enter send · Alt+Enter newline · Esc stop typing",
        (Section::People, Some(_), _) => {
            "f follow · m message · w we've met · c met/close · i invite · Esc back"
        }
        (Section::People, None, _) => "←↑↓→ move · Enter open · a add contact · / search · ? help",
        (Section::Posts, Some(_), _) => "f like · c comment · Esc back",
        (Section::Posts, None, _) => "↑↓ move · Enter open · n new post · f like · s sort · ? help",
        (Section::Events, _, _) => "↑↓ move · Enter open · g going · ? help",
        (Section::Spaces, _, _) => "↑↓ move · Enter open · v save · ? help",
        (Section::Chats, _, _) => "↑↓ move · Enter open · n new chat · ? help",
    };
    let (text, style) = match &ui.status {
        Some((m, true)) => (m.clone(), t.error(t.page())),
        Some((m, false)) => (m.clone(), t.success(t.page())),
        None => (String::new(), t.page()),
    };
    let w = area.width as usize;
    let hint_w = width(hint).min(w / 2);
    let msg = truncate(&text, w.saturating_sub(hint_w + 2));
    let pad = w.saturating_sub(width(&msg) + hint_w + 1);
    let line = Line::from(vec![
        Span::styled(format!(" {msg}"), style),
        Span::raw(" ".repeat(pad.saturating_sub(1))),
        Span::styled(truncate(hint, hint_w), t.muted(t.page())),
    ]);
    frame.render_widget(Paragraph::new(line).style(t.page()), area);
}

// ----- lists ----------------------------------------------------------------------------------

enum Row {
    Heading {
        kicker: Option<String>,
        title: Option<String>,
        gap: bool,
    },
    Cards {
        start: usize,
        len: usize,
        height: u16,
    },
    Note(String),
}

fn columns_for(section: Section, w: u16) -> usize {
    match section {
        Section::People => ((w as usize + 2) / 22).clamp(1, 6),
        Section::Events | Section::Spaces | Section::Chats if w >= 90 => 2,
        _ => 1,
    }
}

fn content_rect(section: Section, area: Rect) -> Rect {
    let max = match section {
        Section::Posts => 84,
        Section::Chats | Section::Events | Section::Spaces => 120,
        Section::People => 140,
    };
    let w = area.width.min(max);
    Rect {
        x: area.x + (area.width - w) / 2,
        width: w,
        ..area
    }
}

fn post_height(ui: &Ui, index: usize, inner_w: usize) -> u16 {
    let p = &ui.posts[index];
    let lines = wrap(&p.text, inner_w).len().min(6) as u16;
    // borders 2 + header 2 + gap 1 + text + gap 1 + footer 1
    7 + lines
}

fn card_height(ui: &Ui, section: Section, index: usize, w: u16) -> u16 {
    match section {
        Section::People => 5,
        Section::Posts => post_height(ui, index, w.saturating_sub(4) as usize),
        Section::Events => 6,
        Section::Spaces => 6,
        Section::Chats => 5,
    }
}

fn draw_list(ui: &mut Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let section = ui.section;
    let si = section.index();
    let area = content_rect(
        section,
        Rect {
            x: area.x + 1,
            width: area.width.saturating_sub(2),
            ..area
        },
    );
    let cols = columns_for(section, area.width);
    ui.columns[si] = cols;
    let gap = 2u16;
    let card_w = (area.width.saturating_sub(gap * (cols as u16 - 1))) / cols as u16;
    // Layout rows.
    let mut rows: Vec<Row> = vec![];
    let mut flat = 0usize;
    for (gi, g) in ui.groups[si].iter().enumerate() {
        if g.kicker.is_some() || g.title.is_some() {
            rows.push(Row::Heading {
                kicker: g.kicker.clone(),
                title: g.title.clone(),
                gap: gi > 0,
            });
        }
        for chunk in g.items.chunks(cols) {
            let height = chunk
                .iter()
                .map(|&i| card_height(ui, section, i, card_w))
                .max()
                .unwrap_or(3);
            rows.push(Row::Cards {
                start: flat,
                len: chunk.len(),
                height,
            });
            flat += chunk.len();
        }
    }
    let loading = ui.loading.get(section.label()).copied().unwrap_or(false);
    if flat == 0 {
        let msg = if ui.unavailable.iter().any(|u| u == section.label()) {
            format!("{} aren't available on this server yet.", section.label())
        } else if loading {
            "Loading…".to_string()
        } else if ui.filter.is_some() {
            "Nothing matches the search.".to_string()
        } else {
            match section {
                Section::People => "No people yet. Press a to add someone you met.".into(),
                Section::Posts => "No posts yet. Press n to share something.".into(),
                Section::Events => "No upcoming events.".into(),
                Section::Spaces => "No spaces yet.".into(),
                Section::Chats => "No chats yet. Press n to start one.".into(),
            }
        };
        rows.push(Row::Note(msg));
    } else if section == Section::Posts {
        rows.push(Row::Note(if loading {
            "Loading more posts…".into()
        } else if ui.feed_more {
            format!(
                "{} posts loaded · scroll on or press L for more",
                ui.posts.len()
            )
        } else {
            format!(
                "You're all caught up · {} posts · sorted by {}",
                ui.posts.len(),
                if ui.post_sort == PostSort::Nearby {
                    "place"
                } else {
                    "time"
                }
            )
        }));
    }
    let heights: Vec<u16> = rows
        .iter()
        .map(|r| match r {
            Row::Heading { gap, kicker, title } => {
                let title_lines = title
                    .as_ref()
                    .map(|t| wrap(t, area.width as usize).len())
                    .unwrap_or(0) as u16;
                title_lines + u16::from(kicker.is_some()) + u16::from(*gap) + 1
            }
            Row::Cards { height, .. } => height + 1,
            Row::Note(_) => 2,
        })
        .collect();
    // Keep the selection visible.
    let sel = ui.selected[si];
    let mut y = 0u32;
    let (mut sel_top, mut sel_bottom) = (0u32, 0u32);
    let mut heading_above = 0u32;
    for (r, h) in rows.iter().zip(&heights) {
        if let Row::Cards { start, len, .. } = r {
            if sel >= *start && sel < start + len {
                sel_top = y.saturating_sub(heading_above);
                sel_bottom = y + *h as u32;
            }
        }
        heading_above = if matches!(r, Row::Heading { .. }) {
            *h as u32
        } else {
            0
        };
        y += *h as u32;
    }
    let view_h = area.height as u32;
    let total_h: u32 = heights.iter().map(|h| *h as u32).sum();
    let mut scroll_v = ui.scroll[si].min(total_h.saturating_sub(view_h));
    if sel_top < scroll_v {
        scroll_v = sel_top;
    } else if sel_bottom > scroll_v + view_h {
        scroll_v = sel_bottom.saturating_sub(view_h);
    }
    ui.scroll[si] = scroll_v;
    // Render visible rows.
    let mut y = 0u32;
    let order = ui.order(section);
    for (r, h) in rows.iter().zip(&heights) {
        let top = y as i64 - scroll_v as i64;
        y += *h as u32;
        if top + (*h as i64) <= 0 || top >= view_h as i64 {
            continue;
        }
        let clip = |dy: i64, height: u16| -> Option<Rect> {
            let ry = area.y as i64 + top + dy;
            if ry < area.y as i64 || ry + height as i64 > area.bottom() as i64 {
                return None;
            }
            Some(Rect::new(area.x, ry as u16, area.width, height))
        };
        match r {
            Row::Heading { kicker, title, gap } => {
                let mut dy = i64::from(*gap);
                if let Some(k) = kicker {
                    if let Some(rect) = clip(dy, 1) {
                        frame.render_widget(
                            Paragraph::new(Span::styled(
                                k.clone(),
                                t.muted(t.page()).add_modifier(Modifier::BOLD),
                            )),
                            rect,
                        );
                    }
                    dy += 1;
                }
                if let Some(title) = title {
                    for line in wrap(title, area.width as usize) {
                        if let Some(rect) = clip(dy, 1) {
                            frame.render_widget(
                                Paragraph::new(Span::styled(
                                    line,
                                    t.page().add_modifier(Modifier::BOLD),
                                )),
                                rect,
                            );
                        }
                        dy += 1;
                    }
                }
            }
            Row::Note(msg) => {
                if let Some(rect) = clip(0, 1) {
                    frame.render_widget(
                        Paragraph::new(Span::styled(msg.clone(), t.muted(t.page()))),
                        rect,
                    );
                }
            }
            Row::Cards { start, len, height } => {
                for k in 0..*len {
                    let x = area.x + k as u16 * (card_w + gap);
                    let ry = area.y as i64 + top;
                    let index = order[start + k];
                    let selected = start + k == sel;
                    // Draw the whole card off-screen, then copy the rows inside the viewport,
                    // so cards cut by the list edge look cut, not squashed.
                    let full = Rect::new(0, 0, card_w, *height);
                    let mut tmp = Buffer::empty(full);
                    draw_card(ui, &mut tmp, full, section, index, selected);
                    let buf = frame.buffer_mut();
                    for dy in 0..*height {
                        let yy = ry + dy as i64;
                        if yy < area.y as i64 || yy >= area.bottom() as i64 {
                            continue;
                        }
                        for dx in 0..card_w {
                            if let Some(cell) = buf.cell_mut(Position::new(x + dx, yy as u16)) {
                                *cell = tmp[(dx, dy)].clone();
                            }
                        }
                    }
                }
            }
        }
    }
}

fn draw_card(
    ui: &Ui,
    buf: &mut Buffer,
    rect: Rect,
    section: Section,
    index: usize,
    selected: bool,
) {
    let t = ui.theme;
    let block = card_block(&t, selected);
    let inner = block.inner(rect);
    block.render(rect, buf);
    // One column of padding inside the card, like the web's card padding.
    let inner = Rect {
        x: inner.x + 1,
        width: inner.width.saturating_sub(2),
        ..inner
    };
    let iw = inner.width as usize;
    let muted = t.muted(t.card());
    let bold = t.card().add_modifier(Modifier::BOLD);
    let lines: Vec<Line> = match section {
        Section::People => {
            let p = &ui.people[index];
            let badge = format!(" {} ", initials(&p.name));
            let sub = match (&p.username, &p.city) {
                (Some(u), _) => format!("@{u}"),
                (None, Some(c)) => c.clone(),
                _ => p
                    .accounts
                    .first()
                    .map(|a| crate::app::platform_name(&a.platform).to_string())
                    .unwrap_or_default(),
            };
            let sync = if p.sync.as_deref() == Some("pending") {
                " ↻"
            } else {
                ""
            };
            vec![
                Line::from(vec![
                    Span::styled(badge, t.pill()),
                    Span::styled(
                        if p.relation == Relation::Close {
                            " ♥"
                        } else {
                            ""
                        },
                        t.accent(t.card()),
                    ),
                ]),
                Line::from(Span::styled(
                    truncate(&format!("{}{sync}", p.name), iw),
                    bold,
                )),
                Line::from(Span::styled(truncate(&sub, iw), muted)),
            ]
        }
        Section::Posts => post_lines(ui, index, iw, Some(6)),
        Section::Events => {
            let e = &ui.events[index];
            let (date, time) = e
                .starts_at
                .map(|s| model::event_when(s, e.ends_at, ui.offset))
                .unwrap_or_default();
            let going = match e.going.len() {
                0 if e.joined => "You're going".to_string(),
                0 => String::new(),
                1 => format!("{} is going", e.going[0]),
                n => format!("{} and {} more are going", e.going[0], n - 1),
            };
            vec![
                Line::from(Span::styled(truncate(&e.title, iw), bold)),
                Line::from(Span::raw(date)),
                Line::from(Span::raw(time)),
                Line::from(Span::styled(truncate(&going, iw), muted)),
            ]
        }
        Section::Spaces => {
            let s = &ui.spaces[index];
            vec![
                Line::from(vec![
                    Span::styled(truncate(&s.title, iw.saturating_sub(2)), bold),
                    Span::styled(if s.saved { " ★" } else { "" }, t.accent(t.card())),
                ]),
                Line::from(Span::styled(truncate(&s.category, iw), muted)),
                Line::from(Span::raw(truncate(s.hours.as_deref().unwrap_or(""), iw))),
                Line::from(Span::styled(
                    truncate(s.address.as_deref().unwrap_or(""), iw),
                    muted,
                )),
            ]
        }
        Section::Chats => {
            let c = &ui.chats[index];
            let time = c
                .last_at
                .map(|x| model::chat_time(x, ui.now, ui.offset))
                .unwrap_or_default();
            let name = format!("({}) {}", initials(&c.title), c.title);
            let pad = iw.saturating_sub(
                width(&name).min(iw.saturating_sub(width(&time) + 1)) + width(&time),
            );
            let preview = wrap(&c.preview(), iw);
            let unread = if c.unread > 0 {
                format!(" {} ", c.unread)
            } else {
                String::new()
            };
            vec![
                Line::from(vec![
                    Span::styled(truncate(&name, iw.saturating_sub(width(&time) + 1)), bold),
                    Span::raw(" ".repeat(pad)),
                    Span::styled(time, muted),
                ]),
                Line::from(Span::styled(
                    preview.first().cloned().unwrap_or_default(),
                    muted,
                )),
                Line::from(vec![
                    Span::styled(
                        truncate(
                            preview.get(1).map(String::as_str).unwrap_or(""),
                            iw.saturating_sub(4),
                        ),
                        muted,
                    ),
                    Span::styled(unread, t.primary()),
                ]),
            ]
        }
    };
    Paragraph::new(lines).style(t.card()).render(inner, buf);
}

fn audience_label(a: &str) -> &'static str {
    match a {
        "public" => "◎ Public",
        "close" => "♥ Close friends",
        "met" => "● Met",
        "restricted" => "⊘ Restricted",
        _ => "⚠ Unreadable",
    }
}

fn post_lines(ui: &Ui, index: usize, iw: usize, max_text: Option<usize>) -> Vec<Line<'static>> {
    let t = ui.theme;
    let p = &ui.posts[index];
    let author = ui.name_for(&p.author_id, &p.author);
    let muted = t.muted(t.card());
    let when = p
        .created_at
        .map(|x| model::relative_time(x, ui.now, ui.offset))
        .unwrap_or_default();
    let mut meta = vec![
        Span::styled(format!("{when} · "), muted),
        Span::styled(audience_label(&p.audience).to_string(), muted),
    ];
    if let Some(l) = &p.location {
        meta.push(Span::styled(
            format!(" · ⌖ {}", truncate(l, iw.saturating_sub(24))),
            t.card(),
        ));
    }
    let mut lines = vec![
        Line::from(vec![
            Span::styled(format!(" {} ", initials(&author)), t.pill()),
            Span::styled(
                format!(" {}", author),
                t.card().add_modifier(Modifier::BOLD),
            ),
        ]),
        Line::from(meta),
        Line::from(""),
    ];
    let text = wrap(&p.text, iw);
    let n = max_text.unwrap_or(usize::MAX);
    let style = if p.readable {
        t.card()
    } else {
        t.error(t.card())
    };
    for (i, l) in text.iter().enumerate() {
        if i + 1 == n && text.len() > n {
            lines.push(Line::from(Span::styled(
                truncate(&format!("{l} …"), iw),
                style,
            )));
            break;
        }
        lines.push(Line::from(Span::styled(l.clone(), style)));
    }
    lines.push(Line::from(""));
    let comments = if p.comments_loaded {
        format!("{} comments", p.comments.len())
    } else {
        "comments".into()
    };
    lines.push(Line::from(vec![
        Span::styled(if p.liked { "♥ " } else { "♡ " }, t.accent(t.card())),
        Span::styled(format!("{}", p.likes), t.card()),
        Span::raw("      "),
        Span::styled(comments, t.accent(t.card())),
    ]));
    lines
}

// ----- details --------------------------------------------------------------------------------

fn draw_detail(ui: &mut Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let back = format!(" ‹ {} ", ui.section.label());
    let panel = Block::default()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .style(t.soft())
        .border_style(t.card_border());
    let inner = panel.inner(area);
    frame.render_widget(panel, area);
    frame.render_widget(
        Paragraph::new(Span::styled(back, t.pill())),
        Rect::new(
            inner.x + 1,
            inner.y,
            inner.width.saturating_sub(1).min(20),
            1,
        ),
    );
    let body = Rect {
        x: inner.x + 2,
        y: inner.y + 2,
        width: inner.width.saturating_sub(4),
        height: inner.height.saturating_sub(2),
    };
    match ui.detail.clone() {
        Some(Detail::Person(_)) => draw_person(ui, frame, body),
        Some(Detail::Post(_)) => draw_post(ui, frame, body),
        Some(Detail::Event(_)) => draw_event(ui, frame, body),
        Some(Detail::Space(_)) => draw_space(ui, frame, body),
        Some(Detail::Chat(_)) => draw_chat(ui, frame, body),
        None => {}
    }
}

fn centered_line(spans: Vec<Span<'static>>, w: usize) -> Line<'static> {
    let lw: usize = spans.iter().map(|s| width(&s.content)).sum();
    let mut out = vec![Span::raw(" ".repeat(w.saturating_sub(lw) / 2))];
    out.extend(spans);
    Line::from(out)
}

fn draw_person(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let Some(p) = ui.detail_person() else { return };
    let w = area.width as usize;
    let base = t.soft();
    let muted = t.muted(base);
    let mut lines = vec![
        centered_line(
            vec![Span::styled(
                format!("  {}  ", initials(&p.name)),
                t.primary(),
            )],
            w,
        ),
        Line::from(""),
        centered_line(
            vec![Span::styled(
                p.name.clone(),
                base.add_modifier(Modifier::BOLD),
            )],
            w,
        ),
    ];
    if let Some(u) = &p.username {
        lines.push(centered_line(vec![Span::styled(format!("@{u}"), muted)], w));
    }
    if let Some(c) = &p.city {
        lines.push(centered_line(
            vec![Span::styled(format!("Lives in {c}"), muted)],
            w,
        ));
    }
    if let Some(m) = &p.met_at {
        lines.push(centered_line(
            vec![Span::styled(format!("You met at {m}"), t.accent(base))],
            w,
        ));
    }
    lines.push(Line::from(""));
    // Web actions: members get Follow | Message | We've met; saved contacts Invite | Message |
    // Met/Close ▾.
    let relation = if p.relation == Relation::Close {
        "Close ▾"
    } else {
        "Met ▾"
    };
    let actions = if p.is_member() {
        vec![
            button(
                &t,
                if p.following {
                    "✓ Following (f)"
                } else {
                    "+ Follow (f)"
                },
                false,
                false,
            ),
            Span::raw("  "),
            button(&t, "✉ Message (m)", true, false),
            Span::raw("  "),
            button(&t, &format!("{relation} (c)"), false, false),
        ]
    } else {
        vec![
            button(&t, "Invite (i)", false, false),
            Span::raw("  "),
            button(&t, "✉ Message (m)", true, false),
            Span::raw("  "),
            button(&t, &format!("{relation} (c)"), false, false),
        ]
    };
    lines.push(centered_line(actions, w));
    lines.push(Line::from(""));
    lines.push(Line::from(vec![
        Span::styled("About", base.add_modifier(Modifier::BOLD)),
        Span::styled("   Posts below", muted),
    ]));
    let mut about: Vec<(String, String)> = vec![("Relationship".into(), p.relation.label().into())];
    if let Some(d) = &p.met_date {
        about.push(("Met on".into(), d.clone()));
    }
    if !p.home_cities.is_empty() {
        about.push(("Home cities".into(), p.home_cities.join(", ")));
    }
    if let Some(ph) = &p.phone {
        about.push(("Phone".into(), ph.clone()));
    }
    if let Some(e) = &p.email {
        about.push(("Email".into(), e.clone()));
    }
    for a in &p.accounts {
        about.push((
            crate::app::platform_name(&a.platform).into(),
            format!(
                "{}{}",
                a.label,
                a.href
                    .as_ref()
                    .map(|h| format!("  {h}"))
                    .unwrap_or_default()
            ),
        ));
    }
    if let Some(n) = &p.notes {
        about.push(("Notes".into(), n.clone()));
    }
    if let Some(s) = &p.sync {
        about.push((
            "Sync".into(),
            if s == "pending" {
                "Waiting to upload".into()
            } else {
                "Synced".into()
            },
        ));
    }
    for (k, v) in about {
        lines.push(Line::from(vec![
            Span::styled(format!("{k:<13}"), muted),
            Span::styled(truncate(&v, w.saturating_sub(14)), base),
        ]));
    }
    if let Some(id) = &p.account_id {
        let posts: Vec<_> = ui
            .posts
            .iter()
            .filter(|x| &x.author_id == id)
            .take(5)
            .collect();
        if !posts.is_empty() {
            lines.push(Line::from(""));
            lines.push(Line::from(Span::styled(
                "Posts",
                base.add_modifier(Modifier::BOLD),
            )));
            for x in posts {
                let when = x
                    .created_at
                    .map(|c| model::relative_time(c, ui.now, ui.offset))
                    .unwrap_or_default();
                lines.push(Line::from(vec![
                    Span::styled(format!("{when}  "), muted),
                    Span::styled(
                        truncate(&x.text.replace('\n', " "), w.saturating_sub(16)),
                        base,
                    ),
                ]));
            }
        }
    }
    frame.render_widget(Paragraph::new(lines).style(base), area);
}

fn draw_post(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let Some(index) = ui.posts.iter().position(|p| Some(p) == ui.detail_post()) else {
        return;
    };
    let p = &ui.posts[index];
    let composer_h = 3u16;
    let [main, composer] =
        Layout::vertical([Constraint::Min(4), Constraint::Length(composer_h)]).areas(area);
    let mut lines = post_lines(ui, index, main.width.saturating_sub(4) as usize, None);
    if let Some(e) = &p.error {
        lines.push(Line::from(Span::styled(
            format!("Reason: {e}"),
            t.muted(t.card()),
        )));
    }
    lines.push(Line::from(""));
    if !p.comments_loaded {
        lines.push(Line::from(Span::styled(
            "Loading comments…",
            t.muted(t.card()),
        )));
    } else if p.comments.is_empty() {
        lines.push(Line::from(Span::styled(
            "No comments yet. Press c to write one.",
            t.muted(t.card()),
        )));
    }
    for c in &p.comments {
        let cname = ui.name_for(&c.author_id, &c.author);
        let when = c
            .created_at
            .map(|x| model::relative_time(x, ui.now, ui.offset))
            .unwrap_or_default();
        lines.push(Line::from(vec![
            Span::styled(format!(" {} ", initials(&cname)), t.pill()),
            Span::styled(
                format!(" {} ", cname),
                t.card().add_modifier(Modifier::BOLD),
            ),
            Span::styled(when, t.muted(t.card())),
        ]));
        for l in wrap(&c.text, (main.width as usize).saturating_sub(9)) {
            lines.push(Line::from(format!("     {l}")));
        }
    }
    let block = card_block(&t, false);
    let inner = block.inner(main);
    let inner = Rect {
        x: inner.x + 1,
        width: inner.width.saturating_sub(2),
        ..inner
    };
    frame.render_widget(block, main);
    let overflow = (lines.len() as u16).saturating_sub(inner.height);
    frame.render_widget(
        Paragraph::new(lines).style(t.card()).scroll((overflow, 0)),
        inner,
    );
    draw_composer(ui, frame, composer, "Write a comment…");
}

fn draw_composer(ui: &Ui, frame: &mut Frame, area: Rect, placeholder: &str) {
    let t = ui.theme;
    let focused = ui.focus == Focus::Composer;
    let block = card_block(&t, focused);
    let inner = block.inner(area);
    frame.render_widget(block, area);
    let text = if ui.composer.value.is_empty() {
        Span::styled(placeholder.to_string(), t.muted(t.card()))
    } else {
        Span::raw(ui.composer.value.replace('\n', " ⏎ "))
    };
    let shown = Line::from(text);
    let w = width(
        &ui.composer
            .value
            .chars()
            .take(ui.composer.cursor)
            .collect::<String>(),
    ) as u16;
    let scroll = w.saturating_sub(inner.width.saturating_sub(1));
    frame.render_widget(
        Paragraph::new(shown).style(t.card()).scroll((0, scroll)),
        inner,
    );
    if focused {
        frame.set_cursor_position(Position::new(
            inner.x + (w - scroll).min(inner.width.saturating_sub(1)),
            inner.y,
        ));
    }
}

fn draw_event(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let Some(e) = ui.detail_event() else { return };
    let base = t.soft();
    let w = area.width as usize;
    let (date, time) = e
        .starts_at
        .map(|s| model::event_when(s, e.ends_at, ui.offset))
        .unwrap_or_default();
    let mut lines = vec![
        Line::from(Span::styled(
            e.title.clone(),
            base.add_modifier(Modifier::BOLD),
        )),
        Line::from(format!("{date} · {time}")),
    ];
    if let Some(v) = e.venue.as_ref().or(e.city.as_ref()) {
        lines.push(Line::from(Span::styled(format!("⌖ {v}"), t.muted(base))));
    }
    lines.push(Line::from(""));
    lines.push(Line::from(vec![button(
        &t,
        if e.joined {
            "✓ Going"
        } else {
            "I'm going (g)"
        },
        !e.joined,
        false,
    )]));
    lines.push(Line::from(""));
    for l in wrap(&e.description, w) {
        lines.push(Line::from(l));
    }
    if let Some(u) = &e.url {
        lines.push(Line::from(""));
        lines.push(Line::from(Span::styled(u.clone(), t.accent(base))));
    }
    if !e.going.is_empty() {
        lines.push(Line::from(""));
        lines.push(Line::from(Span::styled(
            format!("Going: {}", e.going.join(", ")),
            t.muted(base),
        )));
    }
    frame.render_widget(Paragraph::new(lines).style(base), area);
}

fn draw_space(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let Some(s) = ui.detail_space() else { return };
    let base = t.soft();
    let mut lines = vec![
        Line::from(Span::styled(
            s.title.clone(),
            base.add_modifier(Modifier::BOLD),
        )),
        Line::from(Span::styled(s.category.clone(), t.muted(base))),
        Line::from(""),
        Line::from(vec![
            button(
                &t,
                if s.saved {
                    "★ Saved (v)"
                } else {
                    "☆ Save (v)"
                },
                !s.saved,
                false,
            ),
            Span::styled(format!("  {} saves", s.saves), t.muted(base)),
        ]),
        Line::from(""),
    ];
    for (k, v) in [("Address", &s.address), ("Hours", &s.hours)] {
        if let Some(v) = v {
            lines.push(Line::from(vec![
                Span::styled(format!("{k:<9}"), t.muted(base)),
                Span::raw(v.clone()),
            ]));
        }
    }
    lines.push(Line::from(""));
    for l in wrap(&s.description, area.width as usize) {
        lines.push(Line::from(l));
    }
    frame.render_widget(Paragraph::new(lines).style(base), area);
}

fn draw_chat(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let Some(c) = ui.detail_chat() else { return };
    let [head, msgs, composer] = Layout::vertical([
        Constraint::Length(2),
        Constraint::Min(3),
        Constraint::Length(3),
    ])
    .areas(area);
    frame.render_widget(
        Paragraph::new(vec![
            Line::from(vec![
                Span::styled(format!(" {} ", initials(&c.title)), t.pill()),
                Span::styled(
                    format!(" {}", c.title),
                    t.soft().add_modifier(Modifier::BOLD),
                ),
            ]),
            Line::from(Span::styled(
                " End-to-end encrypted (MLS)",
                t.muted(t.soft()),
            )),
        ])
        .style(t.soft()),
        head,
    );
    let w = msgs.width as usize;
    let bubble_w = (w * 3 / 4).max(10);
    let mut lines: Vec<Line> = vec![];
    if c.messages.is_empty() {
        lines.push(Line::from(Span::styled(
            "No messages yet. Say hello!",
            t.muted(t.soft()),
        )));
    }
    for m in &c.messages {
        let when = m
            .created_at
            .map(|x| model::chat_time(x, ui.now, ui.offset))
            .unwrap_or_default();
        let style = if m.mine { t.pill() } else { t.card() };
        let body = wrap(&m.text, bubble_w.saturating_sub(2));
        if !m.mine && c.members.len() > 1 {
            lines.push(Line::from(Span::styled(
                m.author.clone(),
                t.muted(t.soft()),
            )));
        }
        for (i, l) in body.iter().enumerate() {
            let mut text = format!(" {l} ");
            if i + 1 == body.len() {
                text.push_str(&format!(" {when} "));
            }
            let pad = if m.mine {
                w.saturating_sub(width(&text))
            } else {
                0
            };
            lines.push(Line::from(vec![
                Span::raw(" ".repeat(pad)),
                Span::styled(text, style),
            ]));
        }
        lines.push(Line::from(""));
    }
    let overflow = (lines.len() as u16).saturating_sub(msgs.height);
    frame.render_widget(
        Paragraph::new(lines).style(t.soft()).scroll((overflow, 0)),
        msgs,
    );
    draw_composer(ui, frame, composer, "Message… (i to type)");
}

// ----- overlays -------------------------------------------------------------------------------

fn modal(ui: &Ui, frame: &mut Frame, area: Rect, title: &str, w: u16, h: u16) -> Rect {
    let t = ui.theme;
    let rect = centered(area, w, h);
    frame.render_widget(Clear, rect);
    let block = Block::default()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .title(Span::styled(
            format!(" {title} "),
            t.page().add_modifier(Modifier::BOLD),
        ))
        .title_bottom(Span::styled(" Esc close ", t.muted(t.page())))
        .style(t.page())
        .border_style(t.selected_border(t.page()));
    let inner = block.inner(rect);
    frame.render_widget(block, rect);
    Rect {
        x: inner.x + 1,
        width: inner.width.saturating_sub(2),
        ..inner
    }
}

fn field_line(t: &Theme, label: &str, value: &str, focused: bool, w: usize) -> Line<'static> {
    let label_w = 16;
    let field_w = w.saturating_sub(label_w + 1);
    let shown = if width(value) > field_w.saturating_sub(1) {
        let chars: Vec<char> = value.chars().collect();
        let mut s = String::new();
        for c in chars.iter().rev() {
            if width(&s) + 2 >= field_w {
                break;
            }
            s.insert(0, *c);
        }
        format!("…{s}")
    } else {
        value.to_string()
    };
    let cursor = if focused { "▏" } else { "" };
    let pad = field_w.saturating_sub(width(&shown) + width(cursor));
    Line::from(vec![
        Span::styled(
            format!("{label:<label_w$} "),
            if focused {
                t.accent(t.page()).add_modifier(Modifier::BOLD)
            } else {
                t.muted(t.page())
            },
        ),
        Span::styled(
            format!("{shown}{cursor}{}", " ".repeat(pad)),
            if focused { t.pill() } else { t.strong() },
        ),
    ])
}

fn draw_overlay(ui: &Ui, frame: &mut Frame, area: Rect, overlay: &Overlay) {
    let t = ui.theme;
    match overlay {
        Overlay::Help => {
            let inner = modal(ui, frame, area, "Keys", 64, 26);
            let rows = [
                ("1–5, Tab", "People, Posts, Events, Spaces, Chats"),
                ("↑↓←→ hjkl", "Move; PgUp/PgDn, Home/End jump"),
                ("Enter / Esc", "Open / back"),
                ("/", "Search the current list"),
                ("a  +", "Add a contact (paste a link or handle)"),
                ("n", "New post (Posts) or new chat (Chats)"),
                (
                    "f m w c i",
                    "Profile: follow, message, we've met, met/close, invite",
                ),
                ("f c", "Post: like, comment"),
                ("g  v", "Event: going · Space: save"),
                ("s  L", "Posts: sort by place/time · load more"),
                ("r", "Reload this section (contacts also sync)"),
                ("p  t", "Palette (Terracotta/Lagoon/Orchid) · light/dark"),
                ("D  F12", "Debug panel: load, decrypt, requests"),
                ("Alt+Enter", "New line while typing"),
                ("q  Ctrl+Q", "Quit"),
            ];
            let lines: Vec<Line> = rows
                .iter()
                .map(|(k, v)| {
                    Line::from(vec![
                        Span::styled(
                            format!("{k:<13}"),
                            t.accent(t.page()).add_modifier(Modifier::BOLD),
                        ),
                        Span::styled((*v).to_string(), t.page()),
                    ])
                })
                .collect();
            frame.render_widget(Paragraph::new(lines), inner);
        }
        Overlay::AddContact(form) => {
            let inner = modal(ui, frame, area, "Add contact", 76, 22);
            let w = inner.width as usize;
            let mut lines = vec![
                Line::from(Span::styled(
                    "Paste the link from their profile or messenger, or type platform:handle.",
                    t.muted(t.page()),
                )),
                Line::from(""),
            ];
            for (i, f) in form.fields.iter().enumerate() {
                lines.push(field_line(
                    &t,
                    f.label,
                    &f.input.display(),
                    form.focus == i,
                    w,
                ));
                if i == 0 {
                    let note = match (&form.detected, &f.hint) {
                        (Some(d), _) => Span::styled(
                            format!("{:17}✓ {d} · Enter adds it", ""),
                            t.success(t.page()),
                        ),
                        (None, Some(h)) if form.focus == i => {
                            Span::styled(format!("{:17}{h}", ""), t.muted(t.page()))
                        }
                        _ => Span::raw(""),
                    };
                    lines.push(Line::from(note));
                    for a in &form.accounts {
                        lines.push(Line::from(Span::styled(
                            format!(
                                "{:17}● {} · {}",
                                "",
                                crate::app::platform_name(a["platform"].as_str().unwrap_or("")),
                                a["label"].as_str().unwrap_or("")
                            ),
                            t.page(),
                        )));
                    }
                } else if form.focus == i {
                    if let Some(h) = &f.hint {
                        lines.push(Line::from(Span::styled(
                            format!("{:17}{h}", ""),
                            t.muted(t.page()),
                        )));
                    }
                }
            }
            lines.push(Line::from(""));
            lines.push(Line::from(vec![
                Span::styled(
                    format!("{:<16} ", "Relationship"),
                    if form.focus == 5 {
                        t.accent(t.page())
                    } else {
                        t.muted(t.page())
                    },
                ),
                button(&t, "Met", !form.close, form.focus == 5 && !form.close),
                Span::raw(" "),
                button(
                    &t,
                    "Close friend",
                    form.close,
                    form.focus == 5 && form.close,
                ),
                Span::styled("  (Space toggles)", t.muted(t.page())),
            ]));
            lines.push(Line::from(""));
            lines.push(Line::from(vec![
                Span::raw(" ".repeat(17)),
                button(&t, "Save contact", true, form.focus == CONTACT_SUBMIT_ROW),
                Span::styled("   Ctrl+Enter saves from any field", t.muted(t.page())),
            ]));
            if let Some(e) = &form.error {
                lines.push(Line::from(Span::styled(e.clone(), t.error(t.page()))));
            }
            lines.push(Line::from(""));
            lines.push(Line::from(Span::styled(
                "Encrypted on this device before it syncs to your other devices.",
                t.muted(t.page()),
            )));
            frame.render_widget(Paragraph::new(lines), inner);
        }
        Overlay::Compose(c) => {
            let inner = modal(ui, frame, area, "New post", 72, 18);
            let w = inner.width as usize;
            let mut lines = vec![];
            let text_lines = wrap(&c.text.value, w.saturating_sub(2));
            let style = if c.focus == 0 { t.pill() } else { t.strong() };
            for i in 0..5 {
                let l = text_lines.get(i).cloned().unwrap_or_default();
                let cursor = if c.focus == 0 && i + 1 == text_lines.len().min(5) {
                    "▏"
                } else {
                    ""
                };
                let content = if i == 0 && c.text.value.is_empty() {
                    "What did you make, see or find?".to_string()
                } else {
                    format!("{l}{cursor}")
                };
                lines.push(Line::from(Span::styled(
                    format!(" {:<width$}", content, width = w.saturating_sub(2)),
                    style,
                )));
            }
            lines.push(Line::from(""));
            let mut aud = vec![Span::styled(
                format!("{:<16} ", "Audience"),
                if c.focus == 1 {
                    t.accent(t.page())
                } else {
                    t.muted(t.page())
                },
            )];
            for (i, (_, label)) in AUDIENCES.iter().enumerate() {
                aud.push(button(
                    &t,
                    label,
                    i == c.audience,
                    c.focus == 1 && i == c.audience,
                ));
                aud.push(Span::raw(" "));
            }
            lines.push(Line::from(aud));
            lines.push(Line::from(""));
            lines.push(field_line(
                &t,
                "Location",
                &c.location.value,
                c.focus == 2,
                w,
            ));
            lines.push(Line::from(Span::styled(
                format!("{:17}A city (centre only), Label @ lat,lon, or empty", ""),
                t.muted(t.page()),
            )));
            lines.push(Line::from(""));
            lines.push(Line::from(vec![
                Span::raw(" ".repeat(17)),
                button(&t, "Post", true, c.focus == 3),
                Span::styled(
                    "   Enter posts · Alt+Enter new line · Tab next",
                    t.muted(t.page()),
                ),
            ]));
            if let Some(e) = &c.error {
                lines.push(Line::from(Span::styled(e.clone(), t.error(t.page()))));
            }
            frame.render_widget(Paragraph::new(lines), inner);
        }
        Overlay::NewChat(n) => {
            let inner = modal(ui, frame, area, "New chat", 56, 20);
            let mut lines = vec![
                Line::from(Span::styled(
                    "Space selects people · Enter starts the chat",
                    t.muted(t.page()),
                )),
                Line::from(""),
            ];
            let members: Vec<_> = ui
                .people
                .iter()
                .filter(|p| p.account_id.is_some())
                .collect();
            if members.is_empty() {
                lines.push(Line::from(
                    "Chats work with SocialHub members you're connected to.",
                ));
            }
            let start = n
                .cursor
                .saturating_sub(inner.height.saturating_sub(4) as usize);
            for (i, p) in members.iter().enumerate().skip(start) {
                let on = n
                    .selected
                    .contains(p.account_id.as_ref().unwrap_or(&String::new()));
                let style = if i == n.cursor { t.pill() } else { t.page() };
                lines.push(Line::from(Span::styled(
                    format!(" {} {} ", if on { "[x]" } else { "[ ]" }, p.name),
                    style,
                )));
            }
            frame.render_widget(Paragraph::new(lines), inner);
        }
    }
}

// ----- debug panel ------------------------------------------------------------------------------

fn bytes(n: u64) -> String {
    match n {
        n if n >= 1 << 20 => format!("{:.1} MB", n as f64 / (1 << 20) as f64),
        n if n >= 1 << 10 => format!("{:.1} kB", n as f64 / 1024.0),
        n => format!("{n} B"),
    }
}

fn draw_debug(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let base = t.soft();
    let block = Block::default()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .title(Span::styled(" Debug ", base.add_modifier(Modifier::BOLD)))
        .style(base)
        .border_style(t.card_border());
    let inner = block.inner(area);
    frame.render_widget(Clear, area);
    frame.render_widget(block, area);
    let w = inner.width as usize;
    let muted = t.muted(base);
    let unreadable = ui.posts.iter().filter(|p| !p.readable).count();
    let mut lines = vec![
        Line::from(vec![
            Span::styled("Server   ", muted),
            Span::raw(truncate(&ui.api_url, w.saturating_sub(9))),
        ]),
        Line::from(vec![
            Span::styled("Requests ", muted),
            Span::raw(format!(
                "{} · {} · {} errors",
                ui.totals.requests,
                bytes(ui.totals.bytes),
                ui.totals.errors
            )),
        ]),
        Line::from(vec![
            Span::styled("Network  ", muted),
            Span::raw(format!("{:.0} ms total", ui.totals.net_ms)),
        ]),
        Line::from(vec![
            Span::styled("Feed     ", muted),
            Span::raw(format!(
                "{} posts · {} pages · {} unreadable",
                ui.posts.len(),
                ui.feed_pages,
                unreadable
            )),
        ]),
        Line::from(vec![
            Span::styled("People   ", muted),
            Span::raw(format!(
                "{} ({} contacts, {} members)",
                ui.people.len(),
                ui.people.iter().filter(|p| p.is_contact()).count(),
                ui.people.iter().filter(|p| p.is_member()).count()
            )),
        ]),
        Line::from(vec![
            Span::styled("Pending  ", muted),
            Span::raw(format!(
                "{} jobs · {} contacts unsynced",
                ui.pending_jobs,
                ui.people
                    .iter()
                    .filter(|p| p.sync.as_deref() == Some("pending"))
                    .count()
            )),
        ]),
        Line::from(""),
        Line::from(Span::styled(
            "Job          total   net local  req items",
            base.add_modifier(Modifier::BOLD),
        )),
    ];
    for tm in ui
        .timings
        .iter()
        .take(((inner.height as usize).saturating_sub(16)).max(3))
    {
        lines.push(Line::from(vec![
            Span::raw(format!("{:<11}", truncate(&tm.label, 11))),
            Span::raw(format!(
                "{:>7.0}{:>6.0}{:>6.0}{:>5}{:>6}",
                tm.total_ms,
                tm.net.net_ms,
                tm.local_ms(),
                tm.net.requests,
                tm.items
            )),
        ]));
        if let Some(d) = tm.decrypt_ms {
            let per = if tm.items > 0 {
                d / tm.items as f64
            } else {
                0.0
            };
            lines.push(Line::from(Span::styled(
                format!(
                    "  decrypt {d:.0} ms ({per:.2} ms/item){}",
                    if tm.unreadable > 0 {
                        format!(", {} unreadable", tm.unreadable)
                    } else {
                        String::new()
                    }
                ),
                muted,
            )));
        }
    }
    lines.push(Line::from(""));
    lines.push(Line::from(Span::styled(
        "Slowest routes        calls   avg ms",
        base.add_modifier(Modifier::BOLD),
    )));
    let mut routes: Vec<_> = ui.totals.routes.iter().collect();
    routes.sort_by(|a, b| b.1 .1.total_cmp(&a.1 .1));
    for (route, (n, ms)) in routes.into_iter().take(6) {
        lines.push(Line::from(format!(
            "{:<22}{:>5}{:>9.1}",
            truncate(route, 22),
            n,
            ms / *n as f64
        )));
    }
    frame.render_widget(Paragraph::new(lines).style(base), inner);
}

// ----- auth -------------------------------------------------------------------------------------

fn draw_auth(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let pairing_h = if ui.auth.pairing.is_some() && !ui.auth.pair_approved {
        22
    } else {
        0
    };
    let h = (12 + ui.auth.fields.len() as u16 * 2 + pairing_h).min(area.height);
    let rect = centered(area, 72.min(area.width), h);
    let block = Block::default()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .style(t.card())
        .border_style(t.card_border());
    let inner = block.inner(rect);
    frame.render_widget(block, rect);
    let inner = Rect {
        x: inner.x + 2,
        width: inner.width.saturating_sub(4),
        ..inner
    };
    let w = inner.width as usize;
    let mut lines = vec![
        centered_line(
            vec![Span::styled(
                "SocialHub",
                t.accent(t.card()).add_modifier(Modifier::BOLD),
            )],
            w,
        ),
        centered_line(
            vec![Span::styled(
                "People you've met, end-to-end encrypted",
                t.muted(t.card()),
            )],
            w,
        ),
        Line::from(""),
    ];
    let mut modes = vec![];
    for m in &ui.auth.modes {
        let style = if *m == ui.auth.mode {
            t.pill()
        } else {
            t.muted(t.card())
        };
        let style = if *m == ui.auth.mode && ui.auth.focus == 0 {
            style.add_modifier(Modifier::UNDERLINED)
        } else {
            style
        };
        modes.push(Span::styled(format!(" {} ", m.label()), style));
        modes.push(Span::raw("  "));
    }
    lines.push(centered_line(modes, w));
    lines.push(Line::from(""));
    if ui.auth.mode == AuthMode::Unlock {
        if let Some(p) = &ui.auth.locked_path {
            lines.push(Line::from(Span::styled(
                truncate(&format!("Device journal {p}"), w),
                t.muted(t.card()),
            )));
            lines.push(Line::from(""));
        }
    }
    for (i, f) in ui.auth.fields.iter().enumerate() {
        lines.push(field_line_on(
            &t,
            f.label,
            &f.input.display(),
            ui.auth.focus == i + 1,
            w,
        ));
        lines.push(Line::from(""));
    }
    let submit = match ui.auth.mode {
        AuthMode::Unlock => "Unlock",
        AuthMode::Login | AuthMode::Signup if ui.auth.verification_id.is_none() => "Send code",
        AuthMode::Login => "Log in",
        AuthMode::Signup => "Create account",
        AuthMode::Pair if ui.auth.pair_approved => "Finish pairing",
        AuthMode::Pair if ui.auth.pairing.is_some() => "Waiting for approval…",
        AuthMode::Pair => "Show pairing link",
    };
    let focused = ui.auth.focus > ui.auth.fields.len();
    lines.push(centered_line(
        vec![button(
            &t,
            if ui.auth.busy { "Working…" } else { submit },
            true,
            focused,
        )],
        w,
    ));
    if let Some((msg, err)) = &ui.status {
        lines.push(Line::from(""));
        for l in wrap(msg, w) {
            lines.push(Line::from(Span::styled(
                l,
                if *err {
                    t.error(t.card())
                } else {
                    t.success(t.card())
                },
            )));
        }
    }
    if let (Some((url, code)), false) = (&ui.auth.pairing, ui.auth.pair_approved) {
        lines.push(Line::from(""));
        lines.push(Line::from(Span::styled(
            "Open on a signed-in device, check the code, approve:",
            t.muted(t.card()),
        )));
        for l in wrap(url, w) {
            lines.push(Line::from(Span::styled(l, t.accent(t.card()))));
        }
        lines.push(Line::from(vec![
            Span::styled("Code ", t.muted(t.card())),
            Span::styled(code.clone(), t.card().add_modifier(Modifier::BOLD)),
        ]));
        for l in qr_lines(url) {
            lines.push(centered_line(
                vec![Span::styled(
                    l,
                    Style::default()
                        .fg(ratatui::style::Color::Black)
                        .bg(ratatui::style::Color::White),
                )],
                w,
            ));
        }
    }
    frame.render_widget(Paragraph::new(lines).style(t.card()), inner);
    lines_footer(ui, frame, area);
}

fn field_line_on(t: &Theme, label: &str, value: &str, focused: bool, w: usize) -> Line<'static> {
    field_line(t, label, value, focused, w)
}

fn lines_footer(ui: &Ui, frame: &mut Frame, area: Rect) {
    let t = ui.theme;
    let r = Rect::new(area.x, area.bottom() - 1, area.width, 1);
    frame.render_widget(
        Paragraph::new(Span::styled(
            " Tab next field · ←→ on the top row switch mode · Enter submit · Esc/q quit",
            t.muted(t.page()),
        )),
        r,
    );
}

/// QR code with half blocks (two modules per character cell vertically).
pub fn qr_lines(data: &str) -> Vec<String> {
    let Ok(code) = qrcode::QrCode::new(data.as_bytes()) else {
        return vec![];
    };
    let n = code.width();
    let dark = |x: isize, y: isize| -> bool {
        x >= 0
            && y >= 0
            && (x as usize) < n
            && (y as usize) < n
            && code[(x as usize, y as usize)] == qrcode::Color::Dark
    };
    let mut out = vec![];
    let q = 2isize;
    let mut y = -q;
    while y < n as isize + q {
        let mut line = String::new();
        for x in -q..n as isize + q {
            line.push(match (dark(x, y), dark(x, y + 1)) {
                (true, true) => '█',
                (true, false) => '▀',
                (false, true) => '▄',
                (false, false) => ' ',
            });
        }
        out.push(line);
        y += 2;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn wraps_by_width() {
        assert_eq!(wrap("a bb ccc dddd", 6), ["a bb", "ccc", "dddd"]);
        assert_eq!(wrap("abcdefgh", 3), ["abc", "def", "gh"]);
        assert_eq!(wrap("one\ntwo", 10), ["one", "two"]);
        assert_eq!(
            truncate("Neurodivergent Crafting Night", 12),
            "Neurodiverg…"
        );
    }
    #[test]
    fn qr_is_square() {
        let l = qr_lines("https://example.org/#pair");
        assert!(!l.is_empty());
        assert!(l.iter().all(|x| x.chars().count() == l[0].chars().count()));
    }
}
