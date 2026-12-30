package com.filipra.ko_share;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;

import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Har Flutter engine (ऐप + floating patti) me apne aap judta hai. */
public class KoSharePlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel ch;
    private Context ctx;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding b) {
        ctx = b.getApplicationContext();
        ch = new MethodChannel(b.getBinaryMessenger(), "ko_share");
        ch.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding b) {
        if (ch != null) ch.setMethodCallHandler(null);
        ch = null;
    }

    private boolean has(String pkg) {
        try {
            ctx.getPackageManager().getPackageInfo(pkg, 0);
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }

    private Uri uri(String path) {
        return FileProvider.getUriForFile(ctx, ctx.getPackageName() + ".koshare", new File(path));
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result res) {
        try {
            switch (call.method) {
                case "waImage": {
                    String path = call.argument("path");
                    String phone = call.argument("phone");
                    String text = call.argument("text");
                    Uri u = uri(path);
                    for (String pkg : new String[]{"com.whatsapp", "com.whatsapp.w4b"}) {
                        if (!has(pkg)) continue;
                        Intent i = new Intent(Intent.ACTION_SEND);
                        i.setType("image/png");
                        i.setPackage(pkg);
                        i.putExtra(Intent.EXTRA_STREAM, u);
                        if (text != null && !text.isEmpty()) i.putExtra(Intent.EXTRA_TEXT, text);
                        if (phone != null && !phone.isEmpty()) i.putExtra("jid", phone + "@s.whatsapp.net");
                        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
                        ctx.grantUriPermission(pkg, u, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                        ctx.startActivity(i);
                        res.success(true);
                        return;
                    }
                    res.success(false);
                    return;
                }
                case "share": {
                    String path = call.argument("path");
                    String mime = call.argument("mime");
                    String text = call.argument("text");
                    Uri u = uri(path);
                    Intent i = new Intent(Intent.ACTION_SEND);
                    i.setType(mime == null ? "*/*" : mime);
                    i.putExtra(Intent.EXTRA_STREAM, u);
                    if (text != null && !text.isEmpty()) i.putExtra(Intent.EXTRA_TEXT, text);
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    Intent c = Intent.createChooser(i, "Bhejein");
                    c.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    ctx.startActivity(c);
                    res.success(true);
                    return;
                }
                case "saveImage": {
                    String path = call.argument("path");
                    String name = call.argument("name");
                    if (Build.VERSION.SDK_INT >= 29) {
                        ContentValues v = new ContentValues();
                        v.put(MediaStore.Images.Media.DISPLAY_NAME, name);
                        v.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
                        v.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Karo Business");
                        ContentResolver r = ctx.getContentResolver();
                        Uri out = r.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v);
                        if (out == null) { res.success(false); return; }
                        try (InputStream in = new FileInputStream(path); OutputStream os = r.openOutputStream(out)) {
                            byte[] buf = new byte[8192];
                            int n;
                            while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
                        }
                        res.success(true);
                    } else {
                        File dir = ctx.getExternalFilesDir(Environment.DIRECTORY_PICTURES);
                        if (dir == null) { res.success(false); return; }
                        File f = new File(dir, name);
                        try (InputStream in = new FileInputStream(path); OutputStream os = new FileOutputStream(f)) {
                            byte[] buf = new byte[8192];
                            int n;
                            while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
                        }
                        res.success(true);
                    }
                    return;
                }
                default:
                    res.notImplemented();
            }
        } catch (Exception e) {
            res.success(false);
        }
    }
}
