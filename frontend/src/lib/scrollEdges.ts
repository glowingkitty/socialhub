/** Scroll-aware, pointer-transparent edge fades for document and panel scrolling. */
export interface ScrollEdgeOptions {
  mode?: 'window' | 'element';
  /** Optional inset; fades start at the real viewport/panel edge by default. */
  topInset?: number;
  bottomInset?: number;
  size?: number;
  zIndex?: number;
  /** Solid share of the top fade, in percent (the rest fades out). */
  solid?: number;
  subtle?: boolean;
  /** false: no top fade (the scroller draws its own). */
  top?: boolean;
}

export function scrollEdges(node: HTMLElement, initial: ScrollEdgeOptions = {}) {
  let options = initial;
  let pending = 0;
  let destroyed = false;
  let geometryDirty = true;
  let appearanceDirty = true;
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  let color = 'var(--page)';
  let corners = {tl:'0px',tr:'0px',br:'0px',bl:'0px'};
  let bounds = {top:0,bottom:0,left:0,width:0,size:0,visible:false};
  const painted = [new Map<string,string>(), new Map<string,string>()];
  const edges = (['top', 'bottom'] as const).map(direction => {
    const edge = document.createElement('div');
    edge.dataset.scrollEdge = direction;
    edge.dataset.scrollOwner = node.id || 'context-pane';
    edge.setAttribute('aria-hidden', 'true');
    Object.assign(edge.style, {
      position: 'fixed', pointerEvents: 'none', opacity: '0',
      transition: 'opacity 180ms ease-out',
    });
    document.body.append(edge);
    return edge;
  });

  function background() {
    let current: HTMLElement | null = node;
    while (current) {
      const style = getComputedStyle(current);
      const custom = style.getPropertyValue('--scroll-edge-color').trim();
      if (custom) return custom;
      const color = style.backgroundColor;
      if (color && color !== 'transparent' && !/rgba\([^)]*,\s*0\s*\)$/.test(color)) return color;
      current = current.parentElement;
    }
    return 'var(--page)';
  }

  function render() {
    pending = 0;
    if (destroyed) return;
    const mode = options.mode || 'element';
    const topInset = options.topInset ?? 0;
    const bottomInset = options.bottomInset ?? 0;
    // Scroll changes opacity, not the fade's frame. ResizeObserver tracks pane
    // resizing; read styles only on actual geometry/theme changes, before writes.
    if (geometryDirty) {
      const rect = node.getBoundingClientRect();
      const top = mode === 'window' ? topInset : Math.max(0, rect.top) + topInset;
      const bottom = mode === 'window' ? innerHeight - bottomInset : Math.min(innerHeight, rect.bottom) - bottomInset;
      const left = Math.max(0, rect.left);
      const width = Math.max(0, Math.min(innerWidth, rect.right) - left);
      bounds = {top,bottom,left,width,size:Math.min(options.size ?? 64,Math.max(0,(bottom-top)/3)),visible:width>0&&bottom>top&&node.getClientRects().length>0};
    }
    if (appearanceDirty || geometryDirty) {
      color=background();
      const shape=getComputedStyle(node);
      corners={tl:shape.borderTopLeftRadius,tr:shape.borderTopRightRadius,br:shape.borderBottomRightRadius,bl:shape.borderBottomLeftRadius};
    }
    const {top,bottom,left,width,size,visible} = bounds;
    const scroller = mode === 'window' ? document.scrollingElement! : node;
    // iOS rubber-banding moves scrollTop past both ends; clamp so a bounce never flips the fades.
    const limit = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
    const position = Math.min(limit, Math.max(0, scroller.scrollTop));
    const above = String(visible && position > 2),below = String(visible && position < limit - 2);
    if(node.dataset.scrollAbove!==above)node.dataset.scrollAbove=above;
    if(node.dataset.scrollBelow!==below)node.dataset.scrollBelow=below;
    for (const [index, edge] of edges.entries()) {
      const above = index === 0;
      const styles:Record<string,string> = {
        left: `${left}px`, width: `${width}px`, height: `${size}px`,
        top: `${above ? top : bottom - size}px`,
        background: options.subtle
          ? `linear-gradient(to ${above ? "bottom" : "top"}, var(--chrome-fade-stops))`
          : above && options.solid
          ? `linear-gradient(to bottom, ${color} ${options.solid}%, transparent)`
          : `linear-gradient(to ${above ? 'bottom' : 'top'}, ${color}, transparent)`,
        borderRadius: mode === 'element'
          ? above ? topInset ? '0' : `${corners.tl} ${corners.tr} 0 0`
            : `0 0 ${corners.br} ${corners.bl}`
          : '0',
        zIndex: String(options.zIndex ?? (mode === 'window' ? 24 : 44)),
        // The fade follows the distance to the edge (0 at the edge, full one fade-height away):
        // no on/off switching, so scrolling or bouncing near an end cannot flicker it.
        opacity: !visible || (above && options.top === false) ? '0'
          : String(Math.round(Math.min(1, Math.max(0, (above ? position : limit - position) / Math.max(1, size))) * 100) / 100),
        transitionDuration: '0ms',
      };
      for(const [property,value] of Object.entries(styles)) {
        if(painted[index].get(property)===value)continue;
        (edge.style as unknown as Record<string,string>)[property]=value;
        painted[index].set(property,value);
      }
    }
    geometryDirty=false;appearanceDirty=false;
  }
  function schedule() { if (!pending && !destroyed) pending = requestAnimationFrame(render); }
  function geometryChanged(){geometryDirty=true;schedule();}
  function appearanceChanged(){appearanceDirty=true;schedule();}
  function resized(){geometryDirty=true;appearanceDirty=true;schedule();}
  const observer = new ResizeObserver(geometryChanged);
  observer.observe(node);
  if (modeIsWindow()) observer.observe(document.body);
  function modeIsWindow() { return options.mode === 'window'; }
  // Descendant changes can alter scrollHeight without resizing the scroll container.
  const content = new MutationObserver(geometryChanged);
  content.observe(node, { childList: true, subtree: true, characterData: true });
  const palette = new MutationObserver(appearanceChanged);
  palette.observe(document.documentElement, { attributes: true, attributeFilter: ['data-palette', 'data-theme', 'style'] });
  node.addEventListener('scroll', schedule, { passive: true });
  // Panes slide in with a transform; measure their final bounds once the motion ends.
  node.addEventListener('motionend', geometryChanged);
  window.addEventListener('scroll', schedule, { passive: true });
  window.addEventListener('resize', resized, { passive: true });
  motion.addEventListener('change',appearanceChanged);
  schedule();
  return {
    update(value: ScrollEdgeOptions) { options = value; resized(); },
    destroy() {
      destroyed = true; cancelAnimationFrame(pending);
      observer.disconnect(); content.disconnect(); palette.disconnect();
      node.removeEventListener('motionend', geometryChanged);
      node.removeEventListener('scroll', schedule);
      window.removeEventListener('scroll', schedule);
      window.removeEventListener('resize', resized);
      motion.removeEventListener('change',appearanceChanged);
      delete node.dataset.scrollAbove; delete node.dataset.scrollBelow;
      edges.forEach(edge => edge.remove());
    },
  };
}
