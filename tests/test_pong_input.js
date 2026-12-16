'use strict';
const assert = require('node:assert/strict');
const {PongInput, pongKey} = require('../web/pong-input.js');

// A physical key works regardless of the active keyboard layout.
assert.equal(pongKey({code: 'KeyW', key: 'ц'}), 1);
assert.equal(pongKey({code: 'KeyS', key: 'ы'}), 2);
assert.equal(pongKey({code: 'KeyI', key: 'ш'}), 4);
assert.equal(pongKey({code: 'KeyK', key: 'л'}), 8);
assert.equal(pongKey({key: 'Ц'}), 1);
assert.equal(pongKey({code: 'KeyA', key: 'w'}), 0);

// A quick reversal must not turn a queued tap into contradictory buttons.
const input = new PongInput();
input.press(2); input.release(2); input.press(1);
let packet = input.packet();
assert.equal(packet.buttons, 2);
input.acknowledge(packet, 8, 8); // No read: command is retained.
assert.equal(input.packet().buttons, 2);
input.acknowledge(packet, 8, 9);
packet = input.packet();
assert.equal(packet.buttons, 1);
input.acknowledge(packet, 9, 10);
assert.equal(input.queue.length, 0);
assert.equal(input.packet().buttons, 1); // Holding still sends the active level.
input.release(1);
assert.equal(input.packet().buttons, 0);

// Two physically held opposite directions remain neutral.
input.press(1); input.press(2);
assert.equal(input.packet().buttons & 3, 3);
input.releaseAll();
assert.equal(input.packet().buttons, 0);

// A new input arriving during an in-flight request is not acknowledged by it.
const during = new PongInput();
during.press(1);
const inFlight = during.packet();
during.release(1); during.press(4);
during.acknowledge(inFlight, 0, 1);
assert.equal(during.packet().buttons, 4);
console.log('PASS pong input: keyboard layout, queued reversal and simultaneous controls');
