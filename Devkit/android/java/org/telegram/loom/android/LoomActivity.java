package org.telegram.loom.android;

import android.app.NativeActivity;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.text.InputType;
import android.text.TextUtils;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import android.view.inputmethod.SurroundingText;
import android.view.inputmethod.TextAttribute;

public class LoomActivity extends NativeActivity {
    public static final int FLAG_MULTILINE = 1;
    public static final int FLAG_SEARCH = 2;
    public static final int FLAG_SECURE = 4;
    public static final int FLAG_SUBMIT = 8;
    public static final int FLAG_HAS_NEXT = 16;

    private LoomInputView inputView;
    private InputMethodManager imm;
    private volatile long activeSession = 0;
    private volatile int activeFlags = 0;
    private volatile String cachedText = "";
    private volatile int cachedSelStart = 0;
    private volatile int cachedSelEnd = 0;
    private volatile int cachedCompStart = -1;
    private volatile int cachedCompEnd = -1;
    private volatile boolean imeVisible = false;
    private volatile boolean resumed = false;
    private volatile long suppressDismissUntilMs = 0;
    private LoomInputConnection activeConnection;

    private static native boolean nativeBeginBatch(long session);
    private static native boolean nativeEndBatch(long session);
    private static native boolean nativeSetComposingText(long session, String text, int cursor);
    private static native boolean nativeCommitText(long session, String text, int cursor);
    private static native boolean nativeSetComposingRegion(long session, int start, int end);
    private static native boolean nativeFinishComposingText(long session);
    private static native boolean nativeSetSelection(long session, int start, int end);
    private static native boolean nativeReplaceText(long session, int start, int end, String text, int cursor);
    private static native boolean nativeDeleteSurroundingText(long session, int before, int after, boolean codePoints);
    private static native String nativeQueryText(long session, int kind, int arg1, int arg2);
    private static native int[] nativeQueryState(long session);
    private static native long[] nativeMetrics();

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        imm = (InputMethodManager) getSystemService(Context.INPUT_METHOD_SERVICE);
        inputView = new LoomInputView(this);
        addContentView(inputView, new ViewGroup.LayoutParams(1, 1));
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().getDecorView().setOnApplyWindowInsetsListener((view, insets) -> {
                imeVisible = insets.isVisible(WindowInsets.Type.ime());
                return view.onApplyWindowInsets(insets);
            });
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
    }

    @Override
    protected void onPause() {
        resumed = false;
        super.onPause();
    }

    public View getInputView() {
        return inputView;
    }

    public long getActiveSession() {
        return activeSession;
    }

    public String getCurrentText() {
        return cachedText;
    }

    public int getCurrentSelectionStart() {
        return cachedSelStart;
    }

    public int getCurrentSelectionEnd() {
        return cachedSelEnd;
    }

    public int getCurrentComposingStart() {
        return cachedCompStart;
    }

    public int getCurrentComposingEnd() {
        return cachedCompEnd;
    }

    public boolean isSoftKeyboardVisible() {
        return imeVisible;
    }

    public long[] getNativeMetrics() {
        return nativeMetrics();
    }

    public void syncImeSession(
            long session,
            int flags,
            String text,
            int selStart,
            int selEnd,
            int compStart,
            int compEnd,
            boolean restartInput
    ) {
        runOnUiThread(() -> {
            long previous = activeSession;
            activeSession = session;
            activeFlags = flags;
            cachedText = text != null ? text : "";
            cachedSelStart = selStart;
            cachedSelEnd = selEnd;
            cachedCompStart = compStart;
            cachedCompEnd = compEnd;
            if (inputView == null || imm == null) {
                return;
            }
            if (session == 0) {
                activeConnection = null;
                imm.hideSoftInputFromWindow(inputView.getWindowToken(), 0);
                inputView.clearFocus();
                return;
            }
            if (restartInput || session != previous) {
                suppressDismissUntilMs = SystemClock.uptimeMillis() + 600;
                inputView.requestFocus();
                imm.restartInput(inputView);
                imm.showSoftInput(inputView, 0);
                inputView.post(() -> {
                    if (activeSession == session && resumed) {
                        imm.showSoftInput(inputView, 0);
                    }
                });
            } else {
                imm.updateSelection(inputView, selStart, selEnd, compStart, compEnd);
            }
        });
    }

    final class LoomInputView extends View {
        LoomInputView(Context context) {
            super(context);
            setFocusable(true);
            setFocusableInTouchMode(true);
        }

        @Override
        public boolean onCheckIsTextEditor() {
            return activeSession != 0;
        }

        @Override
        public InputConnection onCreateInputConnection(EditorInfo outAttrs) {
            long session = activeSession;
            if (session == 0) {
                return null;
            }
            int flags = activeFlags;
            boolean multiline = (flags & FLAG_MULTILINE) != 0;
            boolean search = (flags & FLAG_SEARCH) != 0;
            boolean secure = (flags & FLAG_SECURE) != 0;
            boolean submit = (flags & FLAG_SUBMIT) != 0;
            boolean hasNext = (flags & FLAG_HAS_NEXT) != 0;

            int inputType = InputType.TYPE_CLASS_TEXT;
            if (secure) {
                inputType |= InputType.TYPE_TEXT_VARIATION_PASSWORD | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
            } else if (multiline) {
                inputType |= InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_AUTO_CORRECT;
            } else {
                inputType |= InputType.TYPE_TEXT_FLAG_AUTO_CORRECT;
            }
            outAttrs.inputType = inputType;

            int action;
            if (search) {
                action = EditorInfo.IME_ACTION_SEARCH;
            } else if (multiline && !submit) {
                action = EditorInfo.IME_ACTION_NONE;
            } else if (submit) {
                action = EditorInfo.IME_ACTION_DONE;
            } else if (hasNext) {
                action = EditorInfo.IME_ACTION_NEXT;
            } else {
                action = EditorInfo.IME_ACTION_DONE;
            }
            outAttrs.imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI | action;
            outAttrs.initialSelStart = cachedSelStart;
            outAttrs.initialSelEnd = cachedSelEnd;
            if (Build.VERSION.SDK_INT >= 30) {
                outAttrs.setInitialSurroundingText(cachedText);
            }
            LoomInputConnection conn = new LoomInputConnection(this, session);
            activeConnection = conn;
            return conn;
        }
    }

    final class LoomInputConnection extends BaseInputConnection {
        private final long sessionId;

        LoomInputConnection(View targetView, long sessionId) {
            super(targetView, true);
            this.sessionId = sessionId;
        }

        @Override
        public boolean beginBatchEdit() {
            return nativeBeginBatch(sessionId);
        }

        @Override
        public boolean endBatchEdit() {
            return nativeEndBatch(sessionId);
        }

        @Override
        public boolean setComposingText(CharSequence text, int newCursorPosition) {
            return nativeSetComposingText(sessionId, text != null ? text.toString() : "", newCursorPosition);
        }

        @Override
        public boolean setComposingRegion(int start, int end) {
            return nativeSetComposingRegion(sessionId, start, end);
        }

        @Override
        public boolean finishComposingText() {
            return nativeFinishComposingText(sessionId);
        }

        @Override
        public boolean commitText(CharSequence text, int newCursorPosition) {
            return nativeCommitText(sessionId, text != null ? text.toString() : "", newCursorPosition);
        }

        @Override
        public boolean setSelection(int start, int end) {
            return nativeSetSelection(sessionId, start, end);
        }

        @Override
        public boolean replaceText(int start, int end, CharSequence text, int newCursorPosition, TextAttribute textAttribute) {
            return nativeReplaceText(sessionId, start, end, text != null ? text.toString() : "", newCursorPosition);
        }

        @Override
        public boolean deleteSurroundingText(int beforeLength, int afterLength) {
            return nativeDeleteSurroundingText(sessionId, beforeLength, afterLength, false);
        }

        @Override
        public boolean deleteSurroundingTextInCodePoints(int beforeLength, int afterLength) {
            return nativeDeleteSurroundingText(sessionId, beforeLength, afterLength, true);
        }

        @Override
        public int getCursorCapsMode(int reqModes) {
            int[] state = nativeQueryState(sessionId);
            if (state == null || state.length < 6 || state[0] == 0) {
                return 0;
            }
            String full = nativeQueryText(sessionId, 3, 0, 0);
            if (full == null) {
                return 0;
            }
            int offset = Math.max(0, Math.min(full.length(), Math.min(state[1], state[2])));
            return TextUtils.getCapsMode(full, offset, reqModes);
        }

        @Override
        public CharSequence getTextBeforeCursor(int n, int flags) {
            if (n < 0) {
                return null;
            }
            return nativeQueryText(sessionId, 0, n, 0);
        }

        @Override
        public CharSequence getTextAfterCursor(int n, int flags) {
            if (n < 0) {
                return null;
            }
            return nativeQueryText(sessionId, 1, n, 0);
        }

        @Override
        public CharSequence getSelectedText(int flags) {
            String selected = nativeQueryText(sessionId, 2, 0, 0);
            return selected != null && !selected.isEmpty() ? selected : null;
        }

        @Override
        public ExtractedText getExtractedText(ExtractedTextRequest request, int flags) {
            int[] state = nativeQueryState(sessionId);
            if (state == null || state.length < 6 || state[0] == 0) {
                return null;
            }
            String full = nativeQueryText(sessionId, 3, 0, 0);
            ExtractedText out = new ExtractedText();
            out.text = full != null ? full : "";
            out.startOffset = 0;
            out.selectionStart = state[1];
            out.selectionEnd = state[2];
            out.flags = (activeFlags & FLAG_MULTILINE) != 0 ? 0 : ExtractedText.FLAG_SINGLE_LINE;
            return out;
        }

        @Override
        public SurroundingText getSurroundingText(int beforeLength, int afterLength, int flags) {
            if (Build.VERSION.SDK_INT < 31 || beforeLength < 0 || afterLength < 0) {
                return null;
            }
            int[] state = nativeQueryState(sessionId);
            if (state == null || state.length < 6 || state[0] == 0) {
                return null;
            }
            String full = nativeQueryText(sessionId, 3, 0, 0);
            if (full == null) {
                return null;
            }
            int len = full.length();
            int selStart = Math.max(0, Math.min(len, state[1]));
            int selEnd = Math.max(selStart, Math.min(len, state[2]));
            int start = Math.max(0, selStart - beforeLength);
            if (start > 0 && start < len && Character.isLowSurrogate(full.charAt(start))) {
                start++;
            }
            int end = Math.min(len, selEnd + afterLength);
            if (end > 0 && end < len && Character.isLowSurrogate(full.charAt(end))) {
                end--;
            }
            if (start > selStart) {
                start = selStart;
            }
            if (end < selEnd) {
                end = selEnd;
            }
            String slice = full.substring(start, end);
            return new SurroundingText(slice, selStart - start, selEnd - start, start);
        }

        @Override
        public boolean sendKeyEvent(KeyEvent event) {
            if (event == null || event.getAction() != KeyEvent.ACTION_DOWN) {
                return true;
            }
            int ch = event.getUnicodeChar();
            if (ch > 0 && !Character.isISOControl(ch)) {
                return nativeCommitText(sessionId, new String(Character.toChars(ch)), 1);
            }
            return true;
        }

        @Override
        public void closeConnection() {
            nativeFinishComposingText(sessionId);
            super.closeConnection();
        }
    }
}
