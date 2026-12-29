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
    <color name="splash_background">#06122B</color>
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
        <item name="android:postSplashScreenTheme">@style/NormalTheme</item>
        <item name="android:statusBarColor">@color/splash_background</item>
        <item name="android:navigationBarColor">@color/splash_background</item>
    </style>
</resources>
''')
# iOS storyboard navy + icon + label
sb=(root/"ios/Runner/Base.lproj/LaunchScreen.storyboard").read_text()
sb=sb.replace('<color key="backgroundColor" red="1" green="1" blue="1" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>',
 '<color key="backgroundColor" red="0.023529412" green="0.070588235" blue="0.168627451" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>')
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
