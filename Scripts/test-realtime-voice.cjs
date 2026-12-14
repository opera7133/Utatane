const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const root = path.resolve(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'apps/Utatane/Resources/RealtimeVoice.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

function makeTransport(getUserMedia) {
  const target = () => {
    const handlers = new Map();
    return {
      addEventListener(name, callback) { handlers.set(name, callback); },
      dispatch(name, event) { return handlers.get(name)?.(event); },
    };
  };
  const messages = [];
  const peers = [];
  const gains = [];
  const meters = new Map();
  let nextTimer = 0;
  let clock = 0;
  let playbackLevel = 0;
  const window = {
    ...target(),
    webkit: { messageHandlers: { realtime: { postMessage: (value) => messages.push(value) } } },
  };
  class Peer {
    constructor() {
      Object.assign(this, target());
      this.iceGatheringState = 'complete';
      this.channel = { ...target(), readyState: 'connecting' };
      this.answers = [];
      peers.push(this);
    }
    addTrack() {}
    createDataChannel(label) {
      assert.equal(label, 'oai-events');
      return this.channel;
    }
    async createOffer() { return { sdp: 'v=0' }; }
    async setLocalDescription(offer) { this.localDescription = offer; }
    async setRemoteDescription(answer) { this.answers.push(answer.sdp); }
    close() { this.closed = true; }
  }
  class Audio {
    async resume() {}
    async close() {}
    createGain() {
      const gain = { gain: {}, connect() {} };
      gains.push(gain);
      return gain;
    }
    createMediaStreamSource() { return { connect() {} }; }
    createAnalyser() { return { getFloatTimeDomainData(samples) { samples.fill(playbackLevel); } }; }
  }
  vm.runInNewContext(script, {
    window, AbortController, RTCPeerConnection: Peer, AudioContext: Audio, MediaStream: class {},
    navigator: { mediaDevices: { getUserMedia } },
    performance: { now: () => clock },
    setTimeout: () => ++nextTimer, clearTimeout() {},
    setInterval(callback) {
      meters.set(++nextTimer, callback);
      return nextTimer;
    },
    clearInterval: (timer) => meters.delete(timer),
  });
  return {
    api: window.utataneRealtime, messages, peers, gains,
    meterAt(now, level) {
      clock = now;
      playbackLevel = level;
      for (const callback of meters.values()) callback();
    },
  };
}

function makeMicrophone() {
  const track = { enabled: true, stop() { this.stopped = true; } };
  return { track, getTracks: () => [track], getAudioTracks: () => [track] };
}

test('the native controls start, mute, adjust volume, and stop the media session', async () => {
  const microphone = makeMicrophone();
  let requested = false;
  const { api, messages, gains, peers } = makeTransport(async () => {
    requested = true;
    return microphone;
  });
  assert.equal(messages[0].type, 'ready');
  assert.equal(requested, false);
  await api.start({ attemptID: 17, volume: 250 });
  assert.equal(requested, true);
  const offer = messages.find(({ type }) => type === 'offer');
  assert.equal(offer.attemptID, 17);
  assert.equal(offer.sdp, 'v=0');
  assert.equal(gains[0].gain.value, 2.5);
  api.setVolume({ attemptID: 17, volume: 75 });
  assert.equal(gains[0].gain.value, 0.75);
  api.setMuted({ attemptID: 17, muted: true });
  assert.equal(microphone.track.enabled, false);
  api.setMuted({ attemptID: 17, muted: false });
  assert.equal(microphone.track.enabled, true);
  api.stop({ attemptID: 17 });
  assert.equal(messages.at(-1).status, 'disconnected');
  assert.equal(microphone.track.stopped, true);
  assert.equal(peers[0].closed, true);
});

test('a stopped attempt releases pending microphone permission and cannot replace a new answer', async () => {
  let grantFirstPermission;
  const firstPermission = new Promise((resolve) => { grantFirstPermission = resolve; });
  const beforeStop = makeMicrophone();
  const afterStop = makeMicrophone();
  let requests = 0;
  const { api, peers, messages } = makeTransport(
    () => ++requests === 1 ? firstPermission : Promise.resolve(afterStop),
  );
  const starting = api.start({ attemptID: 1, volume: 100 });
  api.stop({ attemptID: 1 });
  await api.start({ attemptID: 2, volume: 100 });
  grantFirstPermission(beforeStop);
  await starting;

  await api.receiveAnswer({ attemptID: 1, sdp: 'stale' });
  await api.receiveAnswer({ attemptID: 2, sdp: 'current' });
  api.stop({ attemptID: 1 });

  assert.equal(beforeStop.track.stopped, true);
  assert.equal(afterStop.track.stopped, undefined);
  assert.equal(peers.length, 1);
  assert.deepEqual(peers[0].answers, ['current']);
  assert.deepEqual(messages.map(({ type, attemptID }) => [type, attemptID]), [
    ['ready', undefined], ['stop', 1], ['status', 2], ['offer', 2],
  ]);
});

test('audio activity, subtitles, and server closure reach native code without a web interface', async () => {
  const microphone = makeMicrophone();
  const { api, peers, meterAt, messages } = makeTransport(async () => microphone);
  await api.start({ attemptID: 1, volume: 100 });
  const pc = peers[0];
  const track = { kind: 'audio' };
  pc.dispatch('track', { track });
  meterAt(100, 0.03);
  meterAt(200, 0);
  meterAt(500, 0);
  assert.deepEqual(messages.filter(({ type }) => type === 'speaking').map(({ active }) => active), [true, false]);

  const pushEvent = (event) => pc.channel.dispatch('message', { data: JSON.stringify(event) });
  pushEvent({ type: 'response.output_audio_transcript.delta', delta: 'こんにちは' });
  assert.equal(messages.at(-1).event.delta, 'こんにちは');
  const priorCount = messages.length;
  pushEvent({ type: 'conversation.item.input_audio_transcription.completed', transcript: 'user transcript' });
  assert.equal(messages.length, priorCount);
  pushEvent({ type: 'session.time_limit.warning' });
  assert.equal(messages.at(-1).status, 'timeLimitWarning');
  pushEvent({ type: 'session.closed', reason: 'time_limit' });
  pc.channel.dispatch('close');
  assert.equal(messages.at(-1).status, 'timeLimit');
  assert.equal(microphone.track.stopped, true);
  assert.equal(pc.closed, true);
  assert.equal(messages.filter(({ type }) => type === 'stop').length, 1);
});

test('a denied microphone is reported as a localizable status', async () => {
  const { api, messages, peers } = makeTransport(async () => {
    const error = new Error('permission test');
    error.name = 'NotAllowedError';
    throw error;
  });
  await api.start({ attemptID: 1, volume: 100 });
  assert.equal(messages.at(-1).status, 'microphonePermission');
  assert.match(messages.at(-1).diagnostic, /permission test/);
  assert.equal(peers.length, 0);
});
