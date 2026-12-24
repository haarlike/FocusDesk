const theme = document.querySelector('#theme')
const workspace = document.querySelector('#workspace')
const light = workspace.getAttribute('src')
const system = matchMedia('(prefers-color-scheme: dark)')
let preference
try { preference = localStorage.getItem('focusdesk-theme') } catch {}
function applyTheme() {
  const dark = preference ? preference === 'dark' : system.matches
  document.documentElement.classList.toggle('dark', dark)
  theme.setAttribute('aria-pressed', String(dark))
  workspace.src = dark ? workspace.dataset.dark : light
}
applyTheme()
system.addEventListener('change', applyTheme)
theme.onclick = () => {
  preference = document.documentElement.classList.contains('dark') ? 'light' : 'dark'
  try { localStorage.setItem('focusdesk-theme', preference) } catch {}
  applyTheme()
}

const install = document.querySelector('#install')
function revealInstall() {
  if (location.hash === '#install') install.open = true
}
revealInstall()
window.addEventListener('hashchange', revealInstall)
document.querySelector('a[href="#install"]').onclick = () => { install.open = true }

let video = document.querySelector('video')
const buttons = document.querySelectorAll('[data-clip]')
const caption = document.querySelector('#caption')
const lang = document.documentElement.lang
buttons.forEach(button => {
  button.onclick = () => {
    if (button.getAttribute('aria-pressed') !== 'true') {
      buttons.forEach(item => item.setAttribute('aria-pressed', String(item === button)))
      const path = 'assets/' + button.dataset.clip
      video.pause()
      const previous = video
      video = previous.cloneNode(false)
      video.removeAttribute('poster')
      video.src = path + '.mp4'
      const track = document.createElement('track')
      track.kind = 'captions'
      track.src = path + '.' + lang.slice(0, 2) + '.vtt'
      track.srclang = lang
      track.default = true
      track.label = lang === 'en' ? 'English' : '中文'
      video.replaceChildren(track)
      previous.replaceWith(video)
      track.track.mode = 'showing'
      video.setAttribute('aria-label', button.textContent)
      caption.textContent = button.dataset.description
    }
    video.play().catch(() => { /* Native controls remain available. */ })
  }
})

const play = document.createElement('button')
play.className = 'play'
play.setAttribute('aria-label', lang === 'en' ? 'Play demo' : '播放演示')
play.onclick = () => video.play()
video.addEventListener('play', () => play.remove(), {once:true})
video.parentElement.append(play)
buttons.forEach(button => button.addEventListener('click', () => play.remove()))
