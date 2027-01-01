package com.bafadhl.nizam;

import android.app.Activity;
import android.app.KeyguardManager;
import android.hardware.biometrics.BiometricPrompt;
import android.os.CancellationSignal;
import android.os.SystemClock;
import android.print.PrintManager;
import android.view.View;
import android.view.WindowManager;
import android.content.ContentValues;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.os.Environment;
import android.provider.MediaStore;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebView;
import android.widget.Toast;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public class MainActivity extends Activity {
    private WebView web;
    private ValueCallback<Uri[]> picker;
    private boolean unlocked, prompting;
    private long leftAt;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        web = new WebView(this);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.addJavascriptInterface(this, "Android");
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams params) {
                if (picker != null) picker.onReceiveValue(null);
                picker = cb;
                try {
                    startActivityForResult(params.createIntent(), 1);
                } catch (Exception e) {
                    picker = null;
                    return false;
                }
                return true;
            }
        });
        setContentView(web);
        web.loadUrl("file:///android_asset/index.html");
    }

    private boolean locked() {
        return getPreferences(MODE_PRIVATE).getBoolean("lock", false)
                && getSystemService(KeyguardManager.class).isDeviceSecure();
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (leftAt > 0 && SystemClock.elapsedRealtime() - leftAt > 60000) unlocked = false;
        leftAt = 0;
        if (locked() && !unlocked) authenticate();
        else web.setVisibility(View.VISIBLE);
    }

    @Override
    protected void onStop() {
        super.onStop();
        leftAt = SystemClock.elapsedRealtime();
    }

    @SuppressWarnings("deprecation")
    private void authenticate() {
        web.setVisibility(View.INVISIBLE);
        if (prompting) return;
        prompting = true;
        new BiometricPrompt.Builder(this)
                .setTitle("النظام المتكامل")
                .setSubtitle("أكّد هويتك للمتابعة")
                .setDeviceCredentialAllowed(true)
                .build()
                .authenticate(new CancellationSignal(), getMainExecutor(),
                        new BiometricPrompt.AuthenticationCallback() {
                            @Override
                            public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result) {
                                prompting = false;
                                unlocked = true;
                                web.setVisibility(View.VISIBLE);
                            }

                            @Override
                            public void onAuthenticationError(int code, CharSequence message) {
                                prompting = false;
                                finish();
                            }
                        });
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        web.evaluateJavascript("back()", handled -> {
            if (!"true".equals(handled)) finish();
        });
    }

    @JavascriptInterface
    public boolean lockEnabled() {
        return getPreferences(MODE_PRIVATE).getBoolean("lock", false);
    }

    @JavascriptInterface
    public boolean setLock(boolean on) {
        if (on && !getSystemService(KeyguardManager.class).isDeviceSecure()) return false;
        unlocked = true;
        getPreferences(MODE_PRIVATE).edit().putBoolean("lock", on).apply();
        return true;
    }

    @JavascriptInterface
    public void share(String text) {
        Intent send = new Intent(Intent.ACTION_SEND);
        send.setType("text/plain");
        send.putExtra(Intent.EXTRA_TEXT, text);
        startActivity(Intent.createChooser(send, "مشاركة"));
    }

    @JavascriptInterface
    public void printPage() {
        runOnUiThread(() -> getSystemService(PrintManager.class)
                .print("nizam", web.createPrintDocumentAdapter("nizam"), null));
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request == 1 && picker != null) {
            picker.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(result, data));
            picker = null;
        }
    }

    @JavascriptInterface
    public void saveFile(String name, String text, String type) {
        save(name, text.getBytes(StandardCharsets.UTF_8), type);
    }

    @JavascriptInterface
    public void saveBase64(String name, String data, String type) {
        save(name, Base64.decode(data, Base64.DEFAULT), type);
    }

    @JavascriptInterface
    public String device() {
        return Build.MODEL;
    }

    private void save(String name, byte[] bytes, String type) {
        String message = "تم الحفظ في مجلد التنزيلات";
        try {
            ContentValues values = new ContentValues();
            values.put(MediaStore.Downloads.DISPLAY_NAME, name);
            values.put(MediaStore.Downloads.MIME_TYPE, type);
            values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
            Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            try (OutputStream out = getContentResolver().openOutputStream(uri)) {
                out.write(bytes);
            }
        } catch (Exception e) {
            message = "تعذّر حفظ الملف";
        }
        String shown = message;
        runOnUiThread(() -> Toast.makeText(this, shown, Toast.LENGTH_LONG).show());
    }
}
