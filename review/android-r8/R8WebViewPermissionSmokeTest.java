package com.dominoflashcoin.app;

import android.Manifest;
import android.accessibilityservice.AccessibilityServiceInfo;
import android.app.NotificationManager;
import android.app.UiAutomation;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.SystemClock;
import android.view.View;
import android.view.ViewGroup;
import android.view.accessibility.AccessibilityNodeInfo;
import android.webkit.WebView;
import androidx.test.core.app.ActivityScenario;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public class R8WebViewPermissionSmokeTest {
    private static WebView findWebView(View v) {
        if(v instanceof WebView) return (WebView)v;
        if(v instanceof ViewGroup){
            ViewGroup g=(ViewGroup)v;
            for(int i=0;i<g.getChildCount();i++){
                WebView candidate=findWebView(g.getChildAt(i));
                if(candidate!=null)return candidate;
            }
        }
        return null;
    }

    private static String js(ActivityScenario<MainActivity> s,String expression) throws Exception {
        AtomicReference<String> result=new AtomicReference<>("null");
        CountDownLatch latch=new CountDownLatch(1);
        s.onActivity(activity->{
            WebView w=findWebView(activity.getWindow().getDecorView());
            if(w==null){latch.countDown();return;}
            w.evaluateJavascript(expression,r->{result.set(r);latch.countDown();});
        });
        assertTrue("WebView timed out",latch.await(6,TimeUnit.SECONDS));
        return result.get();
    }

    private static boolean permissionClick(UiAutomation ui,String id) {
        AccessibilityNodeInfo root=ui.getRootInActiveWindow();
        if(root==null)return false;
        for(String prefix:new String[]{"com.android.permissioncontroller","com.google.android.permissioncontroller","com.android.packageinstaller"}){
            List<AccessibilityNodeInfo> nodes=root.findAccessibilityNodeInfosByViewId(prefix+":id/"+id);
            for(AccessibilityNodeInfo n:nodes) {
                if(n.isVisibleToUser() && n.performAction(AccessibilityNodeInfo.ACTION_CLICK))return true;
            }
        }
        return false;
    }

    @Test public void reviewedBridgeUsesSystemPermissionAndActualNativeChannel() throws Exception {
        Context ctx=InstrumentationRegistry.getInstrumentation().getTargetContext();
        assertEquals(49,ctx.getPackageManager().getPackageInfo(ctx.getPackageName(),0).versionCode);
        assertEquals(PackageManager.PERMISSION_DENIED,ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS));
        String choice=InstrumentationRegistry.getArguments().getString("dfcPermissionDecision");
        assertTrue("allow".equals(choice)||"deny".equals(choice));
        boolean allow="allow".equals(choice);
        UiAutomation ui=InstrumentationRegistry.getInstrumentation().getUiAutomation();
        AccessibilityServiceInfo info=ui.getServiceInfo();
        info.flags|=AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS;
        ui.setServiceInfo(info);
        try(ActivityScenario<MainActivity> scenario=ActivityScenario.launch(MainActivity.class)){
            String ready="false";
            for(int tries=0;tries<35&&!"true".equals(ready);tries++){
                ready=js(scenario,"typeof window.dfcStartPermissionSmoke==='function' && window.Capacitor?.isPluginAvailable('PushNotifications')===true");
                if(!"true".equals(ready))SystemClock.sleep(250);
            }
            assertEquals("Pinned reviewed WebView module was not loaded","true",ready);
            js(scenario,"(void window.dfcStartPermissionSmoke(),null)");
            String button=allow?"permission_allow_button":"permission_deny_button";
            boolean clicked=false;
            for(int tries=0;tries<45&&!clicked;tries++){
                clicked=permissionClick(ui,button);
                if(!clicked)SystemClock.sleep(250);
            }
            assertTrue("Did not observe/click the actual Android OS permission modal",clicked);
            String json="null";
            for(int tries=0;tries<40&&"null".equals(json);tries++){
                json=js(scenario,"window.dfcPermissionSmoke??null");
                if("null".equals(json))SystemClock.sleep(250);
            }
            JSONObject result=new JSONObject(json);
            assertEquals(allow?"registration-failed":"permission-denied",result.getString("state"));
            assertFalse(result.getBoolean("registered"));
            assertEquals(1,result.getInt("check"));
            assertEquals(1,result.getInt("prompt"));
            assertEquals(allow?1:0,result.getInt("channel"));
            assertEquals(allow?1:0,result.getInt("registerBlocked"));
            assertEquals(0,result.getInt("edgeBlocked"));
            assertEquals(0,result.getInt("routeBlocked"));
            assertEquals(0,result.getInt("bindingBlocked"));
            assertEquals(allow?PackageManager.PERMISSION_GRANTED:PackageManager.PERMISSION_DENIED,
                    ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS));
            NotificationManager nm=ctx.getSystemService(NotificationManager.class);
            if(allow)assertNotNull(nm.getNotificationChannel("dfc_events"));
            else assertNull(nm.getNotificationChannel("dfc_events"));
            assertEquals("\"retained-in-place\"",js(scenario,"localStorage.getItem('dfc_disposable_smoke')"));
            assertEquals("true",js(scenario,"typeof window.DfcAndroid41?.showUpdater==='function' && window.Capacitor.isPluginAvailable('CapacitorUpdater')"));
        }
    }
}
