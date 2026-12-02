window.$ = require 'jquery'

connect = require './src/connect'
render = require './src/render'
userCssLink = null
detectWidgetHover = require './src/detectWidgetHover'

# Widget bundles resolve their `uebersicht` import against this, so every
# widget shares the page's React and emotion instead of bundling its own.
window.__ubersicht = require './src/uebersicht'
window.__ubWidgets = {}


window.onload = ->
  path = window.location.pathname.split('/')
  screen =
    id: Number(path[1])
    layer: path[2]
  contentEl = document.getElementById('uebersicht')
  contentEl.innerHTML = ''
  userCssLink = Array.from(document.querySelectorAll('link'))
    .find((el) => el.href.match('userMain.css'))

  detectWidgetHover(contentEl);

  state = null
  draw = -> render(state, screen, contentEl)

  load = (widget) ->
    fetchWidget(widget.id).then (implementation) ->
      return unless state.widgets[widget.id] is widget
      widget.implementation = implementation
      draw()
    .catch (error) ->
      widget.loadFailed = true
      console.error("Could not load #{widget.id}", error)

  firstOutput = (widget) -> new Promise (resolve) -> widget.firstOutput = resolve

  applySnapshot = (snapshot) ->
    previous = state
    state = snapshot
    pending = []
    for own id, widget of state.widgets
      old = previous?.widgets[id]
      if old? and !old.loadFailed and old.filePath is widget.filePath and old.mtime is widget.mtime and
          old.serverDriven is widget.serverDriven
        state.widgets[id] = old
      else
        if widget.serverDriven and old?.serverDriven and widget.filePath is old.filePath
          widget.lastResult = old.lastResult
        pending.push(load(widget))
        pending.push(firstOutput(widget)) if !previous and widget.serverDriven
    draw()
    reportDrawn(pending) unless previous

  connect "ws://#{window.location.host}", window.__ubToken, ({type, payload}) ->
    switch type
      when 'STATE' then applySnapshot(payload)
      when 'WIDGET_WANTS_REFRESH' then render.rendered[payload]?.instance.forceRefresh()
      when 'MASTER_STYLE_CHANGED' then reloadUserCSS()
      when 'WIDGET_COMMAND_RAN'
        widget = state?.widgets[payload.id]
        return unless widget?.serverDriven
        widget.lastResult = payload
        widget.firstOutput?()
        delete widget.firstOutput
        mounted = render.rendered[payload.id]
        mounted.instance.receive(payload) if mounted?.widget is widget

# legacy
window.uebersicht =
  makeBgSlice: (canvas) ->
    console.warn 'makeBgSlice has been deprecated. Please use CSS \
      backdrop-filter instead: \
      https://developer.mozilla.org/en-US/docs/Web/CSS/backdrop-filter'

window.addEventListener 'contextmenu', (e) ->
  e.preventDefault()

# The app keeps the window invisible until the page reports its widgets drawn:
# loaded, holding their first result, painted, images decoded. A widget that
# fails to load or never gets a result must not hold the others back, so the
# report goes out after DRAW_PATIENCE at the latest.
DRAW_PATIENCE = 1000

reportDrawn = (widgets) ->
  # A page whose window is covered renders no frames, and has nobody to draw
  # for.
  frame = -> new Promise (resolve) ->
    if document.hidden then resolve() else requestAnimationFrame(resolve)
  decoded = -> Promise.all Array.from(document.images).map (image) ->
    image.decode().catch(->)
  drawn = Promise.all(widgets.map (widget) -> widget.catch(->))
    .then(frame).then(decoded).then(frame)
  patience = new Promise (resolve) -> setTimeout(resolve, DRAW_PATIENCE)
  Promise.race([drawn, patience]).then ->
    window.webkit?.messageHandlers.uebersicht.postMessage('ready')

fetchWidget = (id) -> new Promise (resolve, reject) ->
  scriptTag = document.createElement('SCRIPT')
  scriptTag.id = id
  scriptTag.src = '/widgets/' + id
  scriptTag.onload = ->
    document.head.removeChild(scriptTag)
    resolve(window.__ubWidgets[id])
  scriptTag.onerror = (err) ->
    document.head.removeChild(scriptTag)
    reject(err)
  document.head.appendChild(scriptTag)

reloadUserCSS = ->
  href = userCssLink.href.split('?')[0]
  userCssLink.href = "#{href}?#{new Date().getTime()}"
