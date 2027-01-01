import pathlib
root=pathlib.Path.cwd()
def w(p,s):
    f=root/p; f.parent.mkdir(parents=True,exist_ok=True); f.write_text(s)
launch='''<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@color/splash_background" />
    <item>
        <bitmap android:gravity="center" android:src="@drawable/splash_icon" />
    </item>
</layer-list>
'''
w("android/app/src/main/res/drawable/launch_background.xml",launch)
w("android/app/src/main/res/drawable-v21/launch_background.xml",launch)
w("android/app/src/main/res/values/colors.xml",'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="splash_background">#061257</color>
</resources>
''')
styles='''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar">
        <item name="android:windowBackground">@drawable/launch_background</item>
        <item name="android:statusBarColor">@color/splash_background</item>
        <item name="android:navigationBarColor">@color/splash_background</item>
        <item name="android:windowLightStatusBar">false</item>
    </style>
    <style name="NormalTheme" parent="@android:style/Theme.Black.NoTitleBar">
        <item name="android:windowBackground">@color/splash_background</item>
        <item name="android:statusBarColor">@color/splash_background</item>
        <item name="android:navigationBarColor">@color/splash_background</item>
        <item name="android:windowLightStatusBar">false</item>
    </style>
</resources>
'''
w("android/app/src/main/res/values/styles.xml",styles)
w("android/app/src/main/res/values-night/styles.xml",styles)
w("android/app/src/main/res/values-v31/styles.xml",'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar">
        <item name="android:windowBackground">@drawable/launch_background</item>
        <item name="android:windowSplashScreenBackground">@color/splash_background</item>
        <item name="android:windowSplashScreenAnimatedIcon">@mipmap/ic_launcher</item>
        <item name="android:windowSplashScreenIconBackgroundColor">@color/splash_background</item>
        <item name="android:statusBarColor">@color/splash_background</item>
        <item name="android:navigationBarColor">@color/splash_background</item>
    </style>
</resources>
''')
# iOS storyboard navy + icon + label
sb=(root/"ios/Runner/Base.lproj/LaunchScreen.storyboard").read_text()
sb=sb.replace('<color key="backgroundColor" red="1" green="1" blue="1" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>',
 '<color key="backgroundColor" red="0.023529412" green="0.070588235" blue="0.341176471" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>')
if 'MonterSieci: WiFi Tester' not in sb:
    label='''                            <label opaque="NO" userInteractionEnabled="NO" contentMode="left" horizontalHuggingPriority="251" verticalHuggingPriority="251" text="MonterSieci: WiFi Tester" textAlignment="center" lineBreakMode="tailTruncation" baselineAdjustment="alignBaselines" adjustsFontSizeToFit="NO" translatesAutoresizingMaskIntoConstraints="NO" id="MS1-la-bel">
                                <fontDescription key="fontDescription" type="boldSystem" pointSize="22"/>
                                <color key="textColor" red="1" green="1" blue="1" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>
                                <nil key="highlightedColor"/>
                            </label>
'''
    sb=sb.replace('                        </subviews>',label+'                        </subviews>')
    cons='''                            <constraint firstItem="MS1-la-bel" firstAttribute="centerX" secondItem="Ze5-6b-2t3" secondAttribute="centerX" id="MS2-ce-ntx"/>
                            <constraint firstItem="MS1-la-bel" firstAttribute="top" secondItem="YRO-k0-Ey4" secondAttribute="bottom" constant="20" id="MS3-to-p20"/>
'''
    sb=sb.replace('                        </constraints>',cons+'                        </constraints>')
w("ios/Runner/Base.lproj/LaunchScreen.storyboard",sb)
print("ok")

# Manifest: flutter create w Codemagic może odtworzyć szablon, więc
# uprawnienia i largeHeap dokładamy idempotentnie po rekonstrukcji.
mf = root / "android/app/src/main/AndroidManifest.xml"
if mf.exists():
    s = mf.read_text()
    perms = [
        ('android.permission.INTERNET', ''),
        ('android.permission.ACCESS_WIFI_STATE', ''),
        ('android.permission.CHANGE_WIFI_STATE', ''),
        ('android.permission.CHANGE_WIFI_MULTICAST_STATE', ''),
        ('android.permission.ACCESS_NETWORK_STATE', ''),
        ('android.permission.ACCESS_FINE_LOCATION', ''),
        ('android.permission.NEARBY_WIFI_DEVICES',
         ' android:usesPermissionFlags="neverForLocation"'),
        ('android.permission.READ_EXTERNAL_STORAGE',
         ' android:maxSdkVersion="32"'),
    ]
    for name, extra in perms:
        if name not in s:
            s = s.replace(
                '<application',
                f'<uses-permission android:name="{name}"{extra} />\n    <application',
                1,
            )
    if 'android:largeHeap' not in s:
        s = s.replace('<application', '<application\n        android:largeHeap="true"', 1)
    if 'android:usesCleartextTraffic' not in s:
        s = s.replace('<application', '<application\n        android:usesCleartextTraffic="true"', 1)
    if 'fileprovider' not in s:
        provider = (
            '<provider android:name="androidx.core.content.FileProvider" '
            'android:authorities="${applicationId}.fileprovider" '
            'android:exported="false" android:grantUriPermissions="true">'
            '<meta-data android:name="android.support.FILE_PROVIDER_PATHS" '
            'android:resource="@xml/file_paths" /></provider>\n    '
        )
        s = s.replace('</application>', provider + '</application>', 1)
    mf.write_text(s)
    print("manifest ok")
w("android/app/src/main/res/xml/file_paths.xml", """<?xml version="1.0" encoding="utf-8"?>
<paths>
    <cache-path name="exports" path="exports/" />
</paths>
""")
