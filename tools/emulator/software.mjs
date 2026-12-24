// Lets the client play on the emulator, which has no TV decoder: every video track is opened in
// software mode, and the client, which rejects software decoding, is told "hardware".
// Runs against the inspector `emu.sh debug` opened; a reload of the page undoes it.
const shim = () => {
  const emss = globalThis.tizentvwasm;
  if (!emss) return "this page has no Samsung player";
  if (emss.softwareForEmulator) return "already on";
  const source = emss.ElementaryMediaStreamSource.prototype;
  for (const name of ["addVideoTrack", "addVideoTrackAsync"]) {
    const add = source[name];
    if (add) source[name] = function (config) {
      return add.call(this, { ...config, decodingMode: "software" });
    };
  }
  for (const track of [emss.ElementaryMediaTrack, emss.SideThreadElementaryMediaTrack, emss.ElementaryVideoTrack])
    if (track && "activeDecodingMode" in track.prototype)
      Object.defineProperty(track.prototype, "activeDecodingMode", { get: () => "hardware" });
  emss.softwareForEmulator = true;
  return "software decoding is on";
};

const pages = await (await fetch(process.argv[2] ?? "http://127.0.0.1:9229/json")).json();
const ws = new WebSocket(pages.find((p) => p.type === "page").webSocketDebuggerUrl);
ws.onopen = () =>
  ws.send(JSON.stringify({ id: 1, method: "Runtime.evaluate", params: { expression: `(${shim})()`, returnByValue: true } }));
ws.onmessage = ({ data }) => {
  const { id, result } = JSON.parse(data);
  if (id !== 1) return;
  const text = result.result.value;
  console.log(text ?? result.exceptionDetails?.exception?.description);
  process.exit(text?.endsWith("on") ? 0 : 1);
};
ws.onerror = () => { console.error("the inspector did not answer"); process.exit(1); };
