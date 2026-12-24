import type L from 'leaflet'
import { elementIcon } from './leafletIcon'

/**
 * A map pin in any colour. It has the size and anchors of Leaflet's default
 * pin, which is a PNG and cannot be tinted, so the two can share a map.
 *
 * Built from DOM nodes: there is no markup string to inject into. The colour is
 * `currentColor`, so a configured colour is only ever a CSS property value.
 */

const NS = 'http://www.w3.org/2000/svg'
const PIN = 'M12.5 1.5C6.4 1.5 1.5 6.4 1.5 12.5c0 2.2.7 4.2 1.8 6.1L12.5 39.5l9.2-20.9c1.1-1.9 1.8-3.9 1.8-6.1 0-6.1-4.9-11-11-11z'

// Constants, not theme colours: the pin has to show on any basemap.
const RING_LIGHT = 'rgba(255, 255, 255, 0.95)'
const RING_DARK = 'rgba(17, 17, 17, 0.55)'

export interface MapPin {
  icon: L.DivIcon
  el: SVGSVGElement
}

export interface MapPinState {
  color: string
  blink?: boolean
  stale?: boolean
}

function shape(tag: 'path' | 'circle', attrs: Record<string, string>): SVGElement {
  const el = document.createElementNS(NS, tag)
  for (const [k, v] of Object.entries(attrs)) el.setAttribute(k, v)
  return el
}

export function mapPin(state: MapPinState): MapPin {
  const el = document.createElementNS(NS, 'svg')
  el.setAttribute('viewBox', '0 0 25 41')
  el.setAttribute('width', '25')
  el.setAttribute('height', '41')
  el.setAttribute('aria-hidden', 'true')
  el.appendChild(shape('path', { d: PIN, fill: 'none', stroke: RING_DARK, 'stroke-width': '3' }))
  el.appendChild(shape('path', { d: PIN, fill: 'currentColor', stroke: RING_LIGHT, 'stroke-width': '1.5' }))
  el.appendChild(shape('circle', { cx: '12.5', cy: '12.5', r: '4', fill: RING_LIGHT }))
  paintMapPin(el, state)

  const icon = elementIcon(el, {
    className: 'map-pin',
    iconSize: [25, 41],
    iconAnchor: [12, 41],
    tooltipAnchor: [16, -28],
  })
  return { icon, el }
}

/**
 * Paint the pin itself, never the div Leaflet wraps it in: a cluster drops that
 * div when it takes the marker in and builds a new one when it lets it go.
 */
export function paintMapPin(el: SVGSVGElement, state: MapPinState) {
  el.style.color = state.color
  el.classList.toggle('map-pin-blink', !!state.blink)
  el.classList.toggle('map-pin-stale', !!state.stale)
}
