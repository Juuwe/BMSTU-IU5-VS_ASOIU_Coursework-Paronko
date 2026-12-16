'use strict';

// Events stay queued until the processor reads the corresponding button state.
class PongInput {
    constructor() { this.reset(); }
    reset() { this.held = 0; this.queue = []; }
    press(bit) {
        if (this.held & bit) return;
        this.held |= bit;
        const pair = bit & 3 ? 3 : 12;
        if ((this.held & pair) === pair) {
            // Opposite directions held together are neutral for that player.
            this.queue = this.queue.filter(event => !(event.bit & pair));
        } else {
            this.queue.push({bit});
        }
    }
    release(bit) { this.held &= ~bit; }
    releaseAll() { this.held = 0; }
    packet() {
        const event = this.queue[0];
        if (!event) return {buttons: this.held, event: null};
        const pair = event.bit & 3 ? 3 : 12;
        // Do not mix an earlier queued tap with its opposite currently held key.
        return {buttons: (this.held & ~pair) | event.bit, event};
    }
    acknowledge(packet, beforeReads, afterReads) {
        if (packet.event && afterReads > beforeReads && this.queue[0] === packet.event)
            this.queue.shift();
    }
}

function pongKey(event) {
    const physical = {KeyW: 1, KeyS: 2, KeyI: 4, KeyK: 8};
    if (event.code && event.code !== 'Unidentified') return physical[event.code] || 0;
    const characters = {w: 1, s: 2, i: 4, k: 8, 'ц': 1, 'ы': 2, 'ш': 4, 'л': 8};
    return characters[(event.key || '').toLowerCase()] || 0;
}

if (typeof module !== 'undefined') module.exports = {PongInput, pongKey};
