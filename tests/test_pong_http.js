'use strict';
// Run with a local web/server.py already listening on the supplied URL.
const assert = require('node:assert/strict');
const {PongInput, pongKey} = require('../web/pong-input.js');
const base = process.argv[2] || 'http://127.0.0.1:8000';
async function post(path, body) {
    const response = await fetch(base + path, {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)});
    const value = await response.json();
    if (!response.ok) throw Error(value.error);
    return value;
}
async function main() {
    for (const [down, up, player] of [['KeyS', 'KeyW', 0], ['KeyK', 'KeyI', 1]]) {
        let state = await post('/api/start', {mode: 'pong'});
        const input = new PongInput();
        const bitDown = pongKey({code: down, key: down === 'KeyS' ? 'ы' : 'л'});
        const bitUp = pongKey({code: up, key: up === 'KeyW' ? 'ц' : 'ш'});
        // Tap down and immediately hold up, before the next simulator poll.
        input.press(bitDown); input.release(bitDown); input.press(bitUp);
        const seen = [];
        let previousFrame = state.frame_number;
        for (let i = 0; i < 80; i++) {
            const packet = input.packet();
            const before = state.pong_reads;
            state = await post('/api/frame', {pong: packet.buttons});
            input.acknowledge(packet, before, state.pong_reads);
            if (!input.queue.length) input.release(bitUp);
            if (state.frame_number !== previousFrame) {
                seen.push(state.paddles[player]);
                previousFrame = state.frame_number;
            }
            if (seen.includes(4) && seen.lastIndexOf(3) > seen.indexOf(4)) break;
        }
        assert.ok(seen.includes(4), `player ${player + 1}: down did not reach simulator: ${seen}`);
        assert.ok(seen.lastIndexOf(3) > seen.indexOf(4), `player ${player + 1}: up did not follow: ${seen}`);
        console.log(`PASS player ${player + 1}: queued reversal through HTTP and RTL, positions ${seen.join(', ')}`);
    }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
