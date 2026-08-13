import assert from "node:assert/strict";
import test from "node:test";

import { getSchema } from "@tiptap/core";
import StarterKit from "@tiptap/starter-kit";
import { EditorState } from "@tiptap/pm/state";

import { restoreTrailingSpace } from "./composerTrailingSpace.ts";

// The composer's real schema — see useRichTextEditor's StarterKit config.
const schema = getSchema([
  StarterKit.configure({
    hardBreak: { keepMarks: true },
    heading: false,
    trailingNode: false,
    link: false,
  }),
]);

// Documents here stand in for what tiptap-markdown produces: it trims the
// trailing whitespace, so `setContent("@agent ")` yields exactly `doc("@agent")`.
function stateFor(text) {
  const doc = schema.nodes.doc.create(null, [
    schema.nodes.paragraph.create(null, text ? [schema.text(text)] : []),
  ]);
  return EditorState.create({ schema, doc });
}

function applyTo(text, markdown) {
  const state = stateFor(text);
  const tr = state.tr;
  const changed = restoreTrailingSpace(tr, markdown);
  const next = state.apply(tr);
  return {
    changed,
    text: next.doc.textBetween(0, next.doc.content.size, "\n", "\n"),
  };
}

test("restores the space Markdown parsing dropped from a restored mention", () => {
  const result = applyTo("@marketing-ragu", "@marketing-ragu ");

  assert.equal(result.changed, true);
  assert.equal(result.text, "@marketing-ragu ");
});

test("typing after the restored space leaves the mention intact", () => {
  const state = stateFor("@marketing-ragu");
  const tr = state.tr;
  restoreTrailingSpace(tr, "@marketing-ragu ");
  const restored = state.apply(tr);

  // The caret lands at the end of the document, which is where focus("end")
  // puts it; the next keystroke must not touch the mention name.
  const typed = restored.apply(
    restored.tr.insertText("привет", restored.doc.content.size - 1),
  );

  assert.equal(
    typed.doc.textBetween(0, typed.doc.content.size, "\n", "\n"),
    "@marketing-ragu привет",
  );
});

test("does nothing when the caller did not ask for a trailing space", () => {
  const result = applyTo("@marketing-ragu", "@marketing-ragu");

  assert.equal(result.changed, false);
  assert.equal(result.text, "@marketing-ragu");
});

test("does not double a trailing space the document already kept", () => {
  const result = applyTo("hi ", "hi ");

  assert.equal(result.changed, false);
  assert.equal(result.text, "hi ");
});

test("handles an empty document without inserting at a negative position", () => {
  const result = applyTo("", " ");

  assert.equal(result.text, " ");
});

test("restores after multi-agent restoration, not just a single mention", () => {
  const result = applyTo("@one @two", "@one @two ");

  assert.equal(result.changed, true);
  assert.equal(result.text, "@one @two ");
});
