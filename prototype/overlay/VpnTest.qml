import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common

/**
 * Drives the window with real mouse and keyboard events, then quits.
 * A step that returns false is repeated for up to 15 seconds, then fails.
 * Prints "PASS name" / "FAIL name" lines and "DONE failures=N" for test.sh to read.
 */
Item {
    id: root
    required property Item area
    required property var tile
    required property var app
    property int failures: 0
    property int current: -1

    readonly property TestEvent input: TestEvent {}

    function find(match, from) {
        const item = from ?? area;
        if (!item.visible) return null;
        if (match(item)) return item;
        for (const child of item.children) {
            const hit = find(match, child);
            if (hit) return hit;
        }
        return null;
    }
    function dialog() { return find(i => i.backgroundHeight !== undefined && i.adding !== undefined); }
    function button(text) { return find(i => i.buttonText === text && i.colEnabled !== undefined, dialog()); }
    function row(name) { return find(i => i.profile?.name === name, dialog()); }
    function toggle(name) { return find(i => i.activeColor !== undefined, row(name)); }
    function menu() { return find(i => i.objectName === "vpnMenu", dialog()); }
    function menuItem(text) { return menu() ? find(i => i.buttonText === text, menu()) : null; }
    function field(hint) { return find(i => i.placeholderText === hint, dialog()); }
    function click(item, x) {
        if (!item) return check("item to click exists", false);
        input.mouseClick(item, x ?? item.width / 2, Math.min(item.height / 2, 24), Qt.LeftButton, Qt.NoModifier, 40);
    }
    function rightClick(item) {
        if (!item) return check("item to right-click exists", false);
        input.mouseClick(item, 60, 24, Qt.RightButton, Qt.NoModifier, 40);
    }
    function key(code) { input.keyClick(code, Qt.NoModifier, 40); }
    function check(name, ok) {
        console.log(ok ? "PASS" : "FAIL", name);
        if (!ok) failures++;
    }

    function luminance(c) {
        const f = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    }
    function contrast(a, b) {
        const x = luminance(a), y = luminance(b);
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
    }
    function checkContrast(name, a, b, least) {
        const ratio = contrast(a, b);
        check(`contrast ${name} ${ratio.toFixed(2)} >= ${least}`, ratio >= least);
    }

    property var steps: []
    property int tries: 0

    Timer {
        interval: 350
        running: true
        repeat: true
        onTriggered: {
            if (root.tries === 0) root.current++;
            if (root.current >= root.steps.length) {
                console.log(`DONE failures=${root.failures}`);
                Qt.quit();
                running = false;
                return;
            }
            try {
                if (root.steps[root.current]() !== false) root.tries = 0;
                else if (++root.tries > 42) {
                    root.check(`step ${root.current} finished in time`, false);
                    root.tries = 0;
                }
            } catch (error) {
                root.check(`step ${root.current}: ${error}`, false);
                root.tries = 0;
            }
        }
    }
}
