package com.dominoflashcoin.app;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.WebView;
import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import org.junit.runner.RunWith;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import static org.junit.Assert.*;

// This runs only against the synthetic, offline review app and never invokes
// the install/download interface or the Firebase token registration API.
@RunWith(AndroidJUnit4.class)
public class R8NativeSmokeTest {
    private static final String KEY = "dfc_disposable_smoke";
    private static final String VALUE = "retained-in-place";
    private static WebView findWebView(View v) {
        if (v instanceof WebView) return (WebView) v;
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i=0;i<g.getChildCount();i++) {
                WebView found = findWebView(g.getChildAt(i));
                if (found!=null) return found;
            }
        }
        return null;
    }

    private static String evaluate(ActivityScenario<MainActivity> scenario, String js) throws Exception {
        AtomicReference<String> ref = new AtomicReference<>("null");
        CountDownLatch latch = new CountDownLatch(1);
        scenario.onActivity(activity -> {
            WebView v = findWebView(activity.getWindow().getDecorView());
            if (v==null) { latch.countDown(); return; }
            v.evaluateJavascript(js, result -> {
                ref.set(result);
                latch.countDown();
            });
        });
        assertTrue("WebView timed out", latch.await(8, TimeUnit.SECONDS));
        return ref.get();
    }

    @Test public void exactLocalPluginsAndStorageAcrossUpgrade() throws Exception {
        Context ctx = InstrumentationRegistry.getInstrumentation().getTargetContext();
        assertEquals("com.dominoflashcoin.app", ctx.getPackageName());
        int version = ctx.getPackageManager().getPackageInfo(ctx.getPackageName(), 0).versionCode;
        assertTrue(version == 48 || version == 49);
        SharedPreferences prefs = ctx.getSharedPreferences(KEY, Context.MODE_PRIVATE);
        try (ActivityScenario<MainActivity> scenario=ActivityScenario.launch(MainActivity.class)) {
            String ready = "(function(){return location.origin==='https://localhost'"
                + "&& !!document.getElementById('dfc-smoke')"
                + "&& typeof window.DfcAndroid41?.showUpdater==='function'"
                + "&& window.Capacitor?.isPluginAvailable('CapacitorUpdater')===true;})()";
            String status = "false";
            for (int i=0; i<40 && !"true".equals(status); i++) {
                status=evaluate(scenario,ready);
                if (!"true".equals(status)) SystemClock.sleep(250);
            }
            assertEquals("localhost installer, page or updater missing","true",status);
            String push = evaluate(scenario, "window.Capacitor.isPluginAvailable('PushNotifications')");
            assertEquals(version==49?"true":"false",push);
            if (version==48) {
                assertTrue(prefs.edit().putString(KEY,VALUE).commit());
                assertEquals("\""+VALUE+"\"", evaluate(scenario,
                    "(localStorage.setItem('"+KEY+"','"+VALUE+"'),localStorage.getItem('"+KEY+"'))"));
            } else {
                assertEquals(VALUE,prefs.getString(KEY,null));
                assertEquals("\""+VALUE+"\"", evaluate(scenario,"localStorage.getItem('"+KEY+"')"));
            }
        }
    }
}
