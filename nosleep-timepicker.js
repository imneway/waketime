#!/usr/bin/env osascript -l JavaScript
ObjC.import('AppKit');
ObjC.import('Foundation');

function hasClass(name) {
  return !$.NSClassFromString(name).isNil;
}

function run(argv) {
  const defaultHHMM = argv[0] || '01:00';
  const titleText = argv[1] || 'Auto Sleep Time';
  const enabledInit = argv[2] !== 'false';
  const checkboxLabel = argv.length > 3 && argv[3] ? argv[3] : 'Enable schedule';

  // Locale-aware button labels
  const langId = ObjC.unwrap($.NSLocale.currentLocale.localeIdentifier) || '';
  const isZh = String(langId).toLowerCase().indexOf('zh') === 0;
  const STR_OK = isZh ? '确定' : 'OK';
  const STR_CANCEL = isZh ? '取消' : 'Cancel';

  const [defH, defM] = defaultHHMM.split(':').map(s => parseInt(s, 10));

  const cal = $.NSCalendar.currentCalendar;
  const comps = $.NSDateComponents.alloc.init;
  comps.hour = defH;
  comps.minute = defM;
  const defaultDate = cal.dateFromComponents(comps);

  // Controller subclass for OK/Cancel button actions
  if (!hasClass('_TPController')) {
    ObjC.registerSubclass({
      name: '_TPController',
      methods: {
        'okClicked:': {
          types: ['void', ['id']],
          implementation: function () { $.NSApp.stopModalWithCode(1); },
        },
        'cancelClicked:': {
          types: ['void', ['id']],
          implementation: function () { $.NSApp.stopModalWithCode(0); },
        },
      },
    });
  }
  const controller = $._TPController.alloc.init;

  const winW = 300;
  const winH = 120;
  const win = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer(
    $.NSMakeRect(0, 0, winW, winH),
    1, 2, false
  );
  win.title = titleText;
  win.releasedWhenClosed = false;

  const cv = win.contentView;

  // Row 1 (top): checkbox left, picker right — checkbox label first reads as "master toggle"
  const rowY = 68;
  const checkbox = $.NSButton.alloc.init;
  checkbox.setButtonType(3);
  checkbox.title = checkboxLabel;
  checkbox.state = enabledInit ? 1 : 0;
  checkbox.setFrame($.NSMakeRect(20, rowY, 100, 22));
  cv.addSubview(checkbox);

  const picker = $.NSDatePicker.alloc.init;
  picker.datePickerStyle = 0;
  picker.datePickerElements = 12;
  picker.dateValue = defaultDate;
  // Force 24-hour display
  picker.locale = $.NSLocale.alloc.initWithLocaleIdentifier('en_GB');
  picker.setFrame($.NSMakeRect(winW - 130, rowY - 1, 110, 24));
  cv.addSubview(picker);

  // Row 2 (bottom-right): Cancel + OK
  const btnCancel = $.NSButton.alloc.init;
  btnCancel.title = STR_CANCEL;
  btnCancel.bezelStyle = 1;
  btnCancel.setFrame($.NSMakeRect(winW - 180, 16, 80, 28));
  btnCancel.keyEquivalent = '\x1b';
  btnCancel.target = controller;
  btnCancel.action = 'cancelClicked:';
  cv.addSubview(btnCancel);

  const btnOK = $.NSButton.alloc.init;
  btnOK.title = STR_OK;
  btnOK.bezelStyle = 1;
  btnOK.setFrame($.NSMakeRect(winW - 95, 16, 80, 28));
  btnOK.keyEquivalent = '\r';
  btnOK.target = controller;
  btnOK.action = 'okClicked:';
  cv.addSubview(btnOK);

  // Position: under the menubar icon. The cursor, at the moment the submenu item
  // was clicked, sits in the dropdown below the icon — so mouse.x is a good proxy
  // for the icon's horizontal position.
  const mouse = $.NSEvent.mouseLocation;
  const screens = $.NSScreen.screens;
  let target = $.NSScreen.mainScreen;
  for (let i = 0; i < screens.count; i++) {
    const s = screens.objectAtIndex(i);
    const f = s.frame;
    if (mouse.x >= f.origin.x && mouse.x < f.origin.x + f.size.width &&
        mouse.y >= f.origin.y && mouse.y < f.origin.y + f.size.height) {
      target = s; break;
    }
  }
  const vis = target.visibleFrame;
  // Center horizontally on mouse X, clamp to screen
  let ox = mouse.x - winW / 2;
  const minX = vis.origin.x + 8;
  const maxX = vis.origin.x + vis.size.width - winW - 8;
  if (ox < minX) ox = minX;
  if (ox > maxX) ox = maxX;
  // Top edge just below menubar
  const oy = vis.origin.y + vis.size.height - winH - 4;
  win.setFrameOrigin($.NSMakePoint(ox, oy));

  // Always on top
  win.level = 8; // NSModalPanelWindowLevel

  win.makeKeyAndOrderFront(null);
  $.NSApp.activateIgnoringOtherApps(true);
  const code = $.NSApp.runModalForWindow(win);
  win.close();

  if (code === 1) {
    if (checkbox.state === 0) return 'OFF';
    const fmt = $.NSDateFormatter.alloc.init;
    fmt.dateFormat = 'H:mm';
    return ObjC.unwrap(fmt.stringFromDate(picker.dateValue));
  }
  return '';
}
