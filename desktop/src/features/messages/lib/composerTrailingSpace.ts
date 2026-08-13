import type { Transaction } from "@tiptap/pm/state";

/**
 * Put back a trailing space that Markdown parsing dropped.
 *
 * `tiptap-markdown` trims trailing whitespace while parsing, so restoring the
 * composer with `"@agent "` yields a document that ends flush with the mention
 * name. `focus("end")` then parks the caret against the last letter, and the
 * next keystroke rewrites the mention into `"@agentfoo"` — which resolves to no
 * pubkey, so the message silently stops addressing the agent. That is exactly
 * the state the persistent agent audience restores after every send.
 *
 * Returns `true` when the transaction was modified, so callers can tell whether
 * anything changed.
 */
export function restoreTrailingSpace(
  tr: Transaction,
  markdown: string,
): boolean {
  if (!/\s$/.test(markdown)) {
    return false;
  }

  const end = tr.doc.content.size;
  if (/\s$/.test(tr.doc.textBetween(0, end, "\n", "\n"))) {
    return false;
  }

  // `end` sits after the closing token of the last block; the last text
  // position inside it is one before that.
  tr.insertText(" ", Math.max(0, end - 1));
  return true;
}
