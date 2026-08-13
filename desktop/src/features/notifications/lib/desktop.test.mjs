import assert from "node:assert/strict";
import test from "node:test";

const notifications = [];

class WorkingNotification {
  static permission = "granted";

  constructor(title, options) {
    notifications.push({ title, options });
  }

  close() {}
}

class ThrowingNotification {
  static permission = "granted";

  constructor() {
    throw new Error("notification backend unavailable");
  }
}

// Permission lookups only read `.permission`, so a bare stand-in is enough.
const DeniedNotification = { permission: "denied" };

globalThis.window = { Notification: ThrowingNotification };

const { getDesktopNotificationPermissionState, sendDesktopNotification } =
  await import("./desktop.ts");

function withPlatform(t, platform) {
  const original = Object.getOwnPropertyDescriptor(globalThis, "navigator");
  Object.defineProperty(globalThis, "navigator", {
    configurable: true,
    value: { platform },
  });
  t.after(() => {
    if (original) {
      Object.defineProperty(globalThis, "navigator", original);
    } else {
      delete globalThis.navigator;
    }
  });
}

// Returns the commands invoked through the mocked Tauri IPC bridge.
function withTauriBridge(t, respond) {
  const invoked = [];
  const previousNotification = window.Notification;
  globalThis.isTauri = true;
  window.__TAURI_INTERNALS__ = {
    invoke: async (command) => {
      invoked.push(command);
      return respond(command);
    },
  };
  t.after(() => {
    delete globalThis.isTauri;
    delete window.__TAURI_INTERNALS__;
    window.Notification = previousNotification;
  });
  return invoked;
}

test("constructor failure is a delivery miss and does not prevent a later notification", async (t) => {
  const warnings = [];
  t.mock.method(console, "warn", (...args) => warnings.push(args));

  const failed = await sendDesktopNotification({ title: "First" });

  assert.equal(failed, false);
  assert.equal(warnings.length, 1);
  assert.match(String(warnings[0][1]), /notification backend unavailable/);

  window.Notification = WorkingNotification;

  const delivered = await sendDesktopNotification({
    title: "Second",
    body: "Recovered",
  });

  assert.equal(delivered, true);
  assert.deepEqual(notifications, [
    {
      title: "Second",
      options: { body: "Recovered", silent: true, extra: undefined },
    },
  ]);
});

// block/buzz#2445 — the notification plugin stamps `denied` on Windows at
// every launch (tauri-apps/plugins-workspace#3512), which used to leave the
// Desktop alerts toggle permanently stuck on "blocked in system settings".
test("windows ignores the shim's poisoned denied value and asks the backend", async (t) => {
  withPlatform(t, "Win32");
  const invoked = withTauriBridge(t, () => true);
  window.Notification = DeniedNotification;

  assert.equal(await getDesktopNotificationPermissionState(), "granted");
  assert.deepEqual(invoked, ["plugin:notification|is_permission_granted"]);
});

test("windows reports default, never denied, when the backend withholds", async (t) => {
  withPlatform(t, "Win32");
  withTauriBridge(t, () => false);
  window.Notification = DeniedNotification;

  // "default" keeps the permission request path open, which is what repairs
  // the shim's cached value; "denied" is the dead end this bug reported.
  assert.equal(await getDesktopNotificationPermissionState(), "default");
});

test("windows falls back to default when the backend command fails", async (t) => {
  withPlatform(t, "Win32");
  withTauriBridge(t, () => {
    throw new Error("command not allowed");
  });
  window.Notification = DeniedNotification;

  assert.equal(await getDesktopNotificationPermissionState(), "default");
});

test("non-windows platforms still trust a denied permission", async (t) => {
  withPlatform(t, "Linux x86_64");
  const invoked = withTauriBridge(t, () => true);
  window.Notification = DeniedNotification;

  assert.equal(await getDesktopNotificationPermissionState(), "denied");
  assert.deepEqual(invoked, []);
});
