#!/usr/bin/env osascript -l JavaScript
ObjC.import('AppKit');
ObjC.import('Foundation');
ObjC.import('stdlib');

function hasClass(name) {
  return !$.NSClassFromString(name).isNil;
}

function run(argv) {
  // osascript launches with Prohibited activation policy — it can't take
  // keyboard focus. Accessory (1) lets us become the key app without showing
  // in the Dock, so typed input reaches the date picker.
  const app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1);

  const defaultHHMM = argv[0] || '01:00';
  const titleText = argv[1] || 'Auto Sleep Time';
  // Always default the checkbox to checked — the user opens the picker when
  // they intend to set a time. The `enabled` arg is still honored for the
  // initial picker value (config value vs. placeholder), but not the state.
  const enabledInit = true;
  const checkboxLabel = argv.length > 3 && argv[3] ? argv[3] : 'Enable schedule';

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

  if (!hasClass('_TPController')) {
    ObjC.registerSubclass({
      name: '_TPController',
      methods: {
        'okClicked:': { types: ['void', ['id']],
          implementation: function () { $.NSApp.stopModalWithCode(1); } },
        'cancelClicked:': { types: ['void', ['id']],
          implementation: function () { $.NSApp.stopModalWithCode(0); } },
      },
    });
  }
  const controller = $._TPController.alloc.init;

  // Borderless windows can't become key by default, which blocks text-field
  // editing. Override canBecomeKeyWindow on a subclass so the picker accepts
  // typed input as well as stepper clicks.
  if (!hasClass('_TPWindow')) {
    ObjC.registerSubclass({
      name: '_TPWindow',
      superclass: 'NSWindow',
      methods: {
        canBecomeKeyWindow: { types: ['bool', []],
          implementation: function () { return true; } },
      },
    });
  }

  // Rounded popover body (no triangle)
  const rectW = 300;
  const rectH = 120;
  const corner = 10;
  const winW = rectW;
  const winH = rectH;

  // Position: center horizontally on mouse X, clamp inside the target screen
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
  let ox = mouse.x - winW / 2;
  const minX = vis.origin.x + 4;
  const maxX = vis.origin.x + vis.size.width - winW - 4;
  if (ox < minX) ox = minX;
  if (ox > maxX) ox = maxX;
  const oy = vis.origin.y + vis.size.height - winH - 4;

  // Borderless transparent window with system shadow
  const win = $._TPWindow.alloc.initWithContentRectStyleMaskBackingDefer(
    $.NSMakeRect(0, 0, winW, winH),
    0, 2, false
  );
  win.opaque = false;
  win.backgroundColor = $.NSColor.clearColor;
  win.hasShadow = true;
  win.releasedWhenClosed = false;
  win.level = 8;
  win.setFrameOrigin($.NSMakePoint(ox, oy));

  const cv = win.contentView;
  cv.wantsLayer = true;
  cv.layer.cornerRadius = corner;
  cv.layer.masksToBounds = true;

  // Vibrant translucent background (matches SwiftBar popover material)
  const vev = $.NSVisualEffectView.alloc.init;
  vev.material = 3; // NSVisualEffectMaterialPopover
  vev.blendingMode = 0; // behindWindow — blurs desktop/app underneath
  vev.state = 1; // active
  vev.setFrame($.NSMakeRect(0, 0, rectW, rectH));
  vev.autoresizingMask = 18; // width + height sizable
  cv.addSubview(vev);

  const bodyH = rectH;
  // Row 1: title label (top of body)
  const titleLabel = $.NSTextField.labelWithString(titleText);
  titleLabel.font = $.NSFont.boldSystemFontOfSize(13);
  titleLabel.alignment = 1; // NSTextAlignmentCenter (macOS enum: 2 in old, 1 is center in new; verified 1 works)
  titleLabel.setFrame($.NSMakeRect(12, bodyH - 28, rectW - 24, 18));
  cv.addSubview(titleLabel);

  // Row 2: checkbox + picker
  const rowY = bodyH - 66;
  const checkbox = $.NSButton.alloc.init;
  checkbox.setButtonType(3);
  checkbox.title = checkboxLabel;
  checkbox.state = enabledInit ? 1 : 0;
  checkbox.setFrame($.NSMakeRect(16, rowY, 150, 22));
  cv.addSubview(checkbox);

  const picker = $.NSDatePicker.alloc.init;
  picker.datePickerStyle = 0;
  picker.datePickerElements = 12;
  picker.dateValue = defaultDate;
  picker.locale = $.NSLocale.alloc.initWithLocaleIdentifier('en_GB');
  picker.setFrame($.NSMakeRect(rectW - 130, rowY - 1, 110, 24));
  cv.addSubview(picker);

  // Row 3: buttons (bottom-right)
  const btnY = 12;
  const btnCancel = $.NSButton.alloc.init;
  btnCancel.title = STR_CANCEL;
  btnCancel.bezelStyle = 1;
  btnCancel.setFrame($.NSMakeRect(rectW - 170, btnY, 74, 26));
  btnCancel.keyEquivalent = '\x1b';
  btnCancel.target = controller;
  btnCancel.action = 'cancelClicked:';
  cv.addSubview(btnCancel);

  const btnOK = $.NSButton.alloc.init;
  btnOK.title = STR_OK;
  btnOK.bezelStyle = 1;
  btnOK.setFrame($.NSMakeRect(rectW - 88, btnY, 74, 26));
  btnOK.keyEquivalent = '\r';
  btnOK.target = controller;
  btnOK.action = 'okClicked:';
  cv.addSubview(btnOK);

  win.initialFirstResponder = picker;
  win.makeKeyAndOrderFront(null);
  win.makeFirstResponder(picker);
  app.activateIgnoringOtherApps(true);
  const code = app.runModalForWindow(win);
  win.orderOut(null);

  // Diagnostic log so we can debug save/no-save from the plugin side
  $.system('echo "[$(date +%H:%M:%S)] code=' + code +
           ' state=' + checkbox.state + '" >> /tmp/waketime-picker.log');

  if (Number(code) === 1) {
    if (Number(checkbox.state) === 0) return 'OFF';
    const fmt = $.NSDateFormatter.alloc.init;
    fmt.dateFormat = 'H:mm';
    const s = fmt.stringFromDate(picker.dateValue);
    return ObjC.unwrap(s) || String(s);
  }
  return '';
}
