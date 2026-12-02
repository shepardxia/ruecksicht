var Widget = require('./Widget');
var rendered = {};

function isVisibleOnScreen(widgetId, screenId, state) {
  var settings = state.settings[widgetId] || {};
  var isVisible = false;

  if (settings.hidden) {
    isVisible = false;
  } else if (
    settings.showOnAllScreens ||
    settings.showOnAllScreens === undefined
  ) {
    isVisible = true;
  } else if (settings.showOnMainScreen) {
    isVisible = state.screens.indexOf(screenId) === 0;
  } else if (settings.showOnSelectedScreens) {
    isVisible = (settings.screens || []).indexOf(screenId) !== -1;
  }

  return isVisible;
}

function isInBackground(widgetId, state) {
  const settings = state.settings[widgetId] || {};
  return settings.inBackground === true;
}

function renderWidget(widget, domEl) {
  var prevRendered = rendered[widget.id];

  if (prevRendered && prevRendered.widget === widget) return;
  if (prevRendered) {
    prevRendered.instance.update(widget);
    prevRendered.widget = widget;
  } else {
    var instance = Widget(widget);
    domEl.appendChild(instance.create());
    rendered[widget.id] = {
      instance: instance,
      widget: widget,
    };
  }
  if (widget.lastResult) rendered[widget.id].instance.receive(widget.lastResult);
}

function destroyWidget(id) {
  rendered[id].instance.destroy();
  delete rendered[id];
}

function render(state, screen, domEl) {
  const remaining = new Set(Object.keys(rendered));

  for (var id in state.widgets) {
    const widget = state.widgets[id];

    if (!isVisibleOnScreen(id, screen.id, state)) continue;

    if (
      screen.layer &&
      (screen.layer === 'background') != isInBackground(id, state)
    )
      continue;

    if (widget.implementation) renderWidget(widget, domEl);

    remaining.delete(id);
  }

  remaining.forEach((obsolete) => destroyWidget(obsolete));
}

render.rendered = rendered;
module.exports = render;
