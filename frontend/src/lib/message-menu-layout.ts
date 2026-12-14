/**
 * Where the message long-press menu and its lifted message preview go
 * (Apple counterpart: SocialHubKit MessageMenuLayout.swift, same rules and numbers).
 *
 * The preview is a copy of the message, at most `previewShare` of the visible height; a longer
 * message shows its start with a fade (`previewClipped`), never a hard slice. Preview and menu stay
 * inside `area` (the visible region: safe areas and the tab bar already removed). The menu goes
 * below or above the preview, wherever the preview has to move least; when even a capped preview
 * and the whole menu don't fit, the menu gets the remaining height and scrolls (`menuScrolls`).
 * Photos and videos on wide screens keep the menu beside the preview.
 */
export interface Box { x: number; y: number; width: number; height: number }
export interface MessageMenuLayout { preview: Box; previewClipped: boolean; menu: Box; menuScrolls: boolean }

export const menuGap = 6;
export const previewShare = 0.4;

const clamp = (value: number, low: number, high: number) => high < low ? low : Math.min(Math.max(value, low), high);

export function placeMessageMenu(message: Box, menuSize: { width: number; height: number }, area: Box, own: boolean, media: boolean): MessageMenuLayout {
  const areaBottom = area.y + area.height;
  const areaRight = area.x + area.width;
  const width = Math.min(menuSize.width, area.width);
  const cap = Math.floor(area.height * previewShare);
  const previewHeight = Math.min(message.height, cap);
  const previewClipped = message.height > previewHeight + 0.5;
  const originalTop = clamp(message.y, area.y, areaBottom - previewHeight);

  const side = own ? message.x - width + 10 : message.x + message.width - 10;
  if (media && side >= area.x && side + width <= areaRight) {
    const height = Math.min(menuSize.height, area.height);
    return {
      preview: { x: message.x, y: originalTop, width: message.width, height: previewHeight },
      previewClipped,
      menu: { x: side, y: clamp(originalTop, area.y, areaBottom - height), width, height },
      menuScrolls: height < menuSize.height - 0.5,
    };
  }

  const x = clamp(own ? message.x + message.width - width : message.x, area.x, areaRight - width);
  const menuHeight = Math.max(0, Math.min(menuSize.height, area.height - previewHeight - menuGap));
  const belowTop = clamp(originalTop, area.y, areaBottom - previewHeight - menuGap - menuHeight);
  const aboveTop = clamp(originalTop, area.y + menuHeight + menuGap, areaBottom - previewHeight);
  const below = Math.abs(belowTop - originalTop) <= Math.abs(aboveTop - originalTop);
  const previewTop = below ? belowTop : aboveTop;
  return {
    preview: { x: message.x, y: previewTop, width: message.width, height: previewHeight },
    previewClipped,
    menu: { x, y: below ? previewTop + previewHeight + menuGap : previewTop - menuGap - menuHeight, width, height: menuHeight },
    menuScrolls: menuHeight < menuSize.height - 0.5,
  };
}
