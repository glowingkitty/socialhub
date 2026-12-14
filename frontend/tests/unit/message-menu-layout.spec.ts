import { test, expect } from '@playwright/test';
import { menuGap, placeMessageMenu, type Box, type MessageMenuLayout } from '../../src/lib/message-menu-layout';

// Mirrors apple/SocialHubKit/Tests/SocialHubKitTests/MessageMenuLayoutTests.swift.
const small: Box = { x: 8, y: 60, width: 359, height: 520 };
const large: Box = { x: 8, y: 70, width: 414, height: 720 };
const menu = { width: 278, height: 420 };
const bottom = (box: Box) => box.y + box.height;

function inside(layout: MessageMenuLayout, area: Box) {
  for (const box of [layout.menu, layout.preview]) {
    expect(box.y).toBeGreaterThanOrEqual(area.y - 0.01);
    expect(bottom(box)).toBeLessThanOrEqual(bottom(area) + 0.01);
  }
  expect(layout.menu.x).toBeGreaterThanOrEqual(area.x - 0.01);
  expect(layout.menu.x + layout.menu.width).toBeLessThanOrEqual(area.x + area.width + 0.01);
  const overlap = Math.min(bottom(layout.menu), bottom(layout.preview)) - Math.max(layout.menu.y, layout.preview.y);
  const sideBySide = layout.menu.x >= layout.preview.x + layout.preview.width - 10 || layout.menu.x + layout.menu.width <= layout.preview.x + 10;
  if (!sideBySide) expect(overlap).toBeLessThanOrEqual(0.5);
}

test('a short message keeps its place with the menu below', () => {
  const message = { x: 16, y: 90, width: 200, height: 44 };
  const layout = placeMessageMenu(message, menu, large, false, false);
  expect(layout.preview).toEqual(message);
  expect(layout.previewClipped).toBe(false);
  expect(layout.menu.y).toBe(bottom(message) + menuGap);
  expect(layout.menuScrolls).toBe(false);
  inside(layout, large);
});

test('a message near the bottom puts the menu above, unmoved', () => {
  const message = { x: 100, y: 700, width: 300, height: 60 };
  const layout = placeMessageMenu(message, menu, large, true, false);
  expect(layout.preview.y).toBe(700);
  expect(bottom(layout.menu)).toBe(700 - menuGap);
  expect(layout.menu.x + layout.menu.width).toBeCloseTo(400);
  inside(layout, large);
});

test('the whole menu stays above the tab bar', () => {
  const layout = placeMessageMenu({ x: 16, y: 540, width: 300, height: 60 }, menu, small, false, false);
  expect(layout.menuScrolls).toBe(false);
  expect(layout.menu.height).toBe(menu.height);
  inside(layout, small);
});

test('very long text shows a faded preview and the whole menu', () => {
  for (const area of [small, large]) {
    const layout = placeMessageMenu({ x: 16, y: -900, width: 300, height: 1600 }, menu, area, false, false);
    expect(layout.previewClipped).toBe(true);
    expect(layout.preview.height).toBe(Math.floor(area.height * 0.4));
    inside(layout, area);
    if (area === large) expect(layout.menuScrolls).toBe(false);
  }
});

test('a menu taller than the room scrolls and stays inside', () => {
  const layout = placeMessageMenu({ x: 16, y: 200, width: 300, height: 400 }, { width: 278, height: 700 }, small, false, false);
  expect(layout.menuScrolls).toBe(true);
  expect(layout.menu.height).toBeCloseTo(small.height - layout.preview.height - menuGap);
  inside(layout, small);
});

test('media on a wide screen keeps the menu beside', () => {
  const wide = { x: 8, y: 70, width: 800, height: 900 };
  const photo = { x: 40, y: 300, width: 260, height: 300 };
  const layout = placeMessageMenu(photo, menu, wide, false, true);
  expect(layout.menu.x).toBe(photo.x + photo.width - 10);
  expect(layout.preview).toEqual(photo);
});

test('long media on a phone stacks instead', () => {
  const layout = placeMessageMenu({ x: 40, y: 100, width: 300, height: 600 }, menu, small, false, true);
  expect(layout.previewClipped).toBe(true);
  inside(layout, small);
});
