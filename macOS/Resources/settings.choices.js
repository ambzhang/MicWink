'use strict';

// Each select remains the form value used by saving, connection tests and the native bridge.
const settingsChoices = (() => {
  const controls = [];
  const rebuilders = new Map();
  let dismiss = null;

  function mount(select) {
    const field = select.parentElement;
    const label = field.querySelector('label');
    const trigger = document.createElement('button');
    trigger.className = 'choice-trigger';
    trigger.type = 'button';
    trigger.id = select.id + '-picker';
    trigger.setAttribute('role', 'combobox');
    trigger.setAttribute('aria-haspopup', 'listbox');
    trigger.setAttribute('aria-expanded', 'false');
    const list = document.createElement('div');
    list.className = 'choice-menu';
    list.id = select.id + '-options';
    list.setAttribute('role', 'listbox');
    list.setAttribute('aria-labelledby', label.id);
    list.hidden = true;
    trigger.setAttribute('aria-controls', list.id);
    const title = document.createElement('span');
    title.className = 'choice-title';
    title.id = select.id + '-value';
    const detail = document.createElement('span');
    detail.className = 'choice-detail';
    detail.id = select.id + '-detail';
    trigger.setAttribute('aria-labelledby', label.id + ' ' + title.id);
    const help = select.getAttribute('aria-describedby');
    trigger.setAttribute('aria-describedby', help ? detail.id + ' ' + help : detail.id);
    const arrow = document.createElement('span');
    arrow.className = 'choice-arrow';
    arrow.setAttribute('aria-hidden', 'true');
    trigger.append(title, detail, arrow);

    let options = [];
    let active = select.selectedIndex;
    function sync() {
      const value = select.selectedOptions[0];
      title.textContent = value?.text || '';
      detail.textContent = value?.dataset.detail || '';
      trigger.classList.toggle('choice-muted', value?.dataset.tone === 'muted');
      Array.from(list.children).forEach((row, i) => {
        row.setAttribute('aria-selected', String(i === select.selectedIndex));
      });
    }
    function highlight(index) {
      active = Math.min(Math.max(0, index), options.length - 1);
      Array.from(list.children).forEach((row, i) => row.classList.toggle('is-active', i === active));
      const row = list.children[active];
      trigger.setAttribute('aria-activedescendant', row.id);
      if (row.offsetTop < list.scrollTop) list.scrollTop = row.offsetTop;
      if (row.offsetTop + row.offsetHeight > list.scrollTop + list.clientHeight)
        list.scrollTop = row.offsetTop + row.offsetHeight - list.clientHeight;
    }
    function close() {
      list.hidden = true;
      trigger.setAttribute('aria-expanded', 'false');
      trigger.removeAttribute('aria-activedescendant');
      if (dismiss === close) dismiss = null;
    }
    function open() {
      dismiss?.();
      dismiss = close;
      trigger.focus({preventScroll:true});
      sync();
      list.hidden = false;
      const rect = trigger.getBoundingClientRect();
      const spaceBelow = document.documentElement.clientHeight - rect.bottom;
      field.classList.toggle('opens-up', spaceBelow < list.offsetHeight + 12 && rect.top > spaceBelow);
      trigger.setAttribute('aria-expanded', 'true');
      highlight(select.selectedIndex);
    }
    function choose(index) {
      const changed = select.selectedIndex !== index;
      select.selectedIndex = index;
      sync();
      close();
      trigger.focus({preventScroll:true});
      if (changed) {
        select.dispatchEvent(new Event('input', {bubbles:true}));
        select.dispatchEvent(new Event('change', {bubbles:true}));
      }
    }
    function rebuild() {
      close();
      options = Array.from(select.options);
      list.replaceChildren();
      for (const [index, option] of options.entries()) {
        const row = document.createElement('div');
        row.className = 'choice-option';
        if (option.dataset.tone === 'muted') row.classList.add('choice-muted');
        row.id = select.id + '-option-' + option.value;
        row.setAttribute('role', 'option');
        const name = title.cloneNode(false), description = detail.cloneNode(false);
        name.removeAttribute('id');
        description.removeAttribute('id');
        name.textContent = option.text;
        description.textContent = option.dataset.detail;
        const mark = document.createElement('span');
        mark.className = 'choice-check';
        mark.setAttribute('aria-hidden', 'true');
        row.append(name, description, mark);
        row.addEventListener('mousedown', event => event.preventDefault());
        row.addEventListener('pointermove', () => { if (active !== index) highlight(index); });
        row.addEventListener('click', () => choose(index));
        list.append(row);
      }
      sync();
    }
    trigger.addEventListener('click', () => list.hidden ? open() : close());
    trigger.addEventListener('keydown', event => {
      if (event.metaKey || event.ctrlKey || event.isComposing) return;
      const key = event.key;
      if (key === 'Tab') { close(); return; }
      if (key === 'Escape') {
        if (list.hidden) return;
        close();
      } else if (key === 'Enter' || key === ' ') {
        if (list.hidden) open(); else choose(active);
      } else if (['ArrowDown','ArrowUp','Home','End'].includes(key)) {
        const wasClosed = list.hidden;
        if (wasClosed) open();
        if (key === 'Home') highlight(0);
        else if (key === 'End') highlight(options.length - 1);
        else if (!wasClosed) highlight(active + (key === 'ArrowDown' ? 1 : -1));
      } else if (key.length === 1 && !event.altKey) {
        const i = options.findIndex(option => option.text.toLocaleLowerCase().startsWith(key.toLocaleLowerCase()));
        if (i < 0) return;
        if (list.hidden) open();
        highlight(i);
      } else return;
      event.preventDefault();
      event.stopPropagation();
    });
    document.addEventListener('pointerdown', event => {
      if (!list.hidden && !field.contains(event.target)) close();
    });
    trigger.addEventListener('blur', close);
    select.addEventListener('change', sync);
    label.htmlFor = trigger.id;
    select.hidden = true;
    const control = document.createElement('div');
    control.className = 'choice-control';
    control.append(trigger, list);
    field.append(control);
    rebuild();
    rebuilders.set(select.id,rebuild);
    controls.push(sync);
  }
  document.querySelectorAll('.choice-field select').forEach(mount);
  return {sync: () => controls.forEach(refresh => refresh()), optionsChanged: id => rebuilders.get(id)?.()};
})();
