const wave = document.querySelector('#wave g');
for (let i = 0; i < 36; ++i) {
  const p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
  const k = i / 35;
  p.setAttribute('d', 'M-20 ' + (495 + 215 * k) +
    ' C245 ' + (751 - k * 175) + ' 350 ' + (728 - 180 * k) + ' 611 ' + (509 + 97 * k) +
    ' S1110 ' + (775 - k * 320) + ' 1480 ' + (98 + k * 475));
  p.setAttribute('opacity', String(0.25 + 0.18 * Math.cos(k * 9)));
  wave.append(p);
}
const video = document.querySelector('video');
const start = document.querySelector('#play');
start.hidden = false;
video.controls = false;
function play() {
  video.controls = true;
  start.hidden = true;
  video.play().catch(() => { start.hidden = false; });
}
start.addEventListener('click', play);
document.querySelector('.watch').addEventListener('click', play);
video.addEventListener('ended', () => { start.hidden = false; });
const screenImage = document.querySelector('#screen');
const choices = document.querySelectorAll('[data-image]');
for (const choice of choices) {
  choice.addEventListener('click', () => {
    for (const other of choices) other.setAttribute('aria-pressed', String(choice === other));
    screenImage.src = 'images/rc5/' + choice.dataset.image + '.png';
    screenImage.alt = choice.querySelector('strong').textContent + '畫面';
    if (matchMedia('(max-width: 760px)').matches) screenImage.scrollIntoView({ block: 'nearest' });
  });
}
const dialog = document.querySelector('dialog');
document.querySelector('.preview').addEventListener('click', () => {
  const zoom = dialog.querySelector('img');
  zoom.src = screenImage.src;
  zoom.alt = screenImage.alt;
  dialog.showModal();
});
dialog.addEventListener('click', () => dialog.close());
