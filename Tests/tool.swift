// 验收用的小工具：查窗口、发按键和鼠标。accept.py 会编它。
//   window <pid>                 → 窗口号 x y 宽 高（主窗口，浮在最前时也认；屏幕坐标，左上为原点）
//   menus <pid>               → 开着的菜单，每行：窗口号 x y 宽 高
//   key <pid> <键码> [cmd opt ctrl shift]   只发给那个进程，不用在前台
//   press <pid> <文字>        按下名字里有这段文字的按钮（走辅助功能，不动指针）；没有就返回 1
//   pmove / pclick <pid> <窗口号> <x> <y>   鼠标事件只发给那个进程，不动真的指针（屏幕坐标）
//   hold <pid> <键码>         按住不放：按下、自动重复 5 次、松开
//   swipe <x> <y> <右> <上> [wheel]   触控板双指滑，带开始和结束；加 wheel 就是没有手势的滚轮。这三个也是真鼠标
//   pinch <x> <y> <量> [shift]        双指捏合，分 10 次发
//   pan <x> <y> <右> <下>             ⇧＋拖；右、下都是 0 时是 ⇧＋双击
//   move <x> <y> / click <x> <y> / drag <x> <y> <x2> <y2>   真鼠标，会占用屏幕
import AppKit

let a = Array(CommandLine.arguments.dropFirst())
func post(_ type: CGEventType, _ x: Double, _ y: Double) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!.post(tap: .cghidEventTap)
    usleep(20_000)
}
switch a[0] {
case "window":
    let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
    let mine = list.filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(a[1]) && [0, 3].contains($0[kCGWindowLayer as String] as? Int) && ($0[kCGWindowIsOnscreen as String] as? Bool) == true }
    func rect(_ w: [String: Any]) -> CGRect { CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)! }
    guard let w = mine.max(by: { rect($0).width * rect($0).height < rect($1).width * rect($1).height }) else { exit(1) }
    let r = rect(w)
    print(w[kCGWindowNumber as String]!, Int(r.minX), Int(r.minY), Int(r.width), Int(r.height))
case "menus":
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
    for w in list where (w[kCGWindowOwnerPID as String] as? Int) == Int(a[1]) && (w[kCGWindowLayer as String] as? Int) == 101 {
        let r = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)!
        print(w[kCGWindowNumber as String]!, Int(r.minX), Int(r.minY), Int(r.width), Int(r.height))
    }
case "key":
    let code = CGKeyCode(a[2])!
    var flags: CGEventFlags = []
    let names: [String: CGEventFlags] = ["cmd": .maskCommand, "opt": .maskAlternate, "ctrl": .maskControl, "shift": .maskShift]
    a.dropFirst(3).forEach { flags.insert(names[$0]!) }
    if (123...126).contains(code) { flags.formUnion([.maskNumericPad, .maskSecondaryFn]) }
    if [96, 97].contains(code) { flags.insert(.maskSecondaryFn) }
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags
        event.postToPid(pid_t(a[1])!)
        usleep(30_000)
    }
case "hold":
    for step in 0...6 {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(a[2])!, keyDown: step < 6)!
        event.flags = (123...126).contains(Int(a[2])!) ? [.maskNumericPad, .maskSecondaryFn] : []
        event.setIntegerValueField(.keyboardEventAutorepeat, value: (1...5).contains(step) ? 1 : 0)
        event.postToPid(pid_t(a[1])!)
        usleep(60_000)
    }
case "swipe", "pinch", "pan":
    let from = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
    func send(_ event: CGEvent) {
        event.post(tap: .cghidEventTap)
        usleep(30_000)
    }
    post(.mouseMoved, from.x, from.y)
    func mouse(_ type: CGEventType, _ point: CGPoint, clicks: Int64 = 1) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
        event.flags = .maskShift
        event.setIntegerValueField(.mouseEventClickState, value: clicks)
        send(event)
    }
    let steps = 10, isWheel = a.last == "wheel"
    switch a[0] {
    case "swipe":
        let right = Double(a[3])!, up = Double(a[4])!
        for i in 0...(steps + 1) {              // 开始、10 次移动、结束
            let moving = (1...steps).contains(i) ? 1.0 / Double(steps) : 0
            // 合成的事件没有「自然滚动」标记：往上是正，往右是负
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(up * moving), wheel2: Int32(-right * moving), wheel3: 0)!
            if !isWheel { event.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : i > steps ? 4 : 2) }
            send(event)
        }
    case "pinch":
        for i in 0...(steps + 1) {
            let event = CGEvent(source: nil)!
            event.type = CGEventType(rawValue: 29)!                       // 手势
            event.flags = a.last == "shift" ? .maskShift : []
            event.setIntegerValueField(CGEventField(rawValue: 110)!, value: 8)   // 捏合
            event.setIntegerValueField(CGEventField(rawValue: 132)!, value: i == 0 ? 1 : i > steps ? 4 : 2)
            event.setDoubleValueField(CGEventField(rawValue: 113)!, value: (1...steps).contains(i) ? Double(a[3])! / Double(steps) : 0)
            send(event)
        }
    default:
        let right = Double(a[3])!, down = Double(a[4])!
        if right == 0, down == 0 {
            for n in [1, 2] as [Int64] { mouse(.leftMouseDown, from, clicks: n); mouse(.leftMouseUp, from, clicks: n) }
        } else {
            mouse(.leftMouseDown, from)
            for i in 1...steps { let t = Double(i) / Double(steps); mouse(.leftMouseDragged, CGPoint(x: from.x + right * t, y: from.y + down * t)) }
            mouse(.leftMouseUp, CGPoint(x: from.x + right, y: from.y + down))
        }
    }
case "press":
    func find(_ element: AXUIElement, _ depth: Int) -> AXUIElement? {
        func value(_ name: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(element, name as CFString, &v); return v }
        if value(kAXRoleAttribute) as? String == "AXButton",
           [kAXTitleAttribute, kAXDescriptionAttribute].contains(where: { (value($0) as? String)?.contains(a[2]) == true }) { return element }
        guard depth < 8, let children = value(kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        return children.lazy.compactMap { find($0, depth + 1) }.first
    }
    guard let button = find(AXUIElementCreateApplication(pid_t(a[1])!), 0), AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { exit(1) }
case "pmove", "pclick":
    let pid = pid_t(a[1])!, window = Int64(a[2])!, point = CGPoint(x: Double(a[3])!, y: Double(a[4])!)
    func send(_ type: CGEventType) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: window)
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: window)
        event.setIntegerValueField(.mouseEventClickState, value: type == .mouseMoved ? 0 : 1)
        event.postToPid(pid)
        usleep(40_000)
    }
    send(.mouseMoved)
    if a[0] == "pclick" { send(.leftMouseDown); send(.leftMouseUp) }
case "move": post(.mouseMoved, Double(a[1])!, Double(a[2])!)
case "click":
    let x = Double(a[1])!, y = Double(a[2])!
    post(.mouseMoved, x, y); post(.leftMouseDown, x, y); usleep(40_000); post(.leftMouseUp, x, y)
case "drag":
    let v = a[1...4].map { Double($0)! }
    post(.leftMouseDown, v[0], v[1])
    for i in 1...20 { let t = Double(i) / 20; post(.leftMouseDragged, v[0] + (v[2] - v[0]) * t, v[1] + (v[3] - v[1]) * t) }
    usleep(100_000); post(.leftMouseUp, v[2], v[3])
default: exit(2)
}
