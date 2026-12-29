// One name per Gmail thread. The feed gives a decimal number and Gmail's page
// the same number in hexadecimal, which is also the form its links accept.
function canonicalThread(value) {
  const id = String(value ?? '').slice(0, 256).replace(/^#/, '').replace(/^thread-[af]:/, '');
  if (!/^[1-9]\d{16,19}$/.test(id)) return id;
  const number = BigInt(id);
  return number < (1n << 64n) ? number.toString(16).padStart(16, '0') : id;
}
function decimalThread(value) {
  const id = canonicalThread(value);
  return /^[0-9a-f]{16}$/.test(id) ? BigInt(`0x${id}`).toString() : '';
}
module.exports = { canonicalThread, decimalThread };
