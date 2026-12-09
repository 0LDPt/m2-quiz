param(
    [string]$VersionCode = "1",
    [string]$VersionName = "1.0"
)

$ErrorActionPreference = "Stop"
$ROOT = "D:\DeepSeek\apk-m2"
$JAVA_HOME = "C:\Program Files\Microsoft\jdk-17.0.21.21-hotspot"
$JAVA = Join-Path $JAVA_HOME "bin\java.exe"
$JAVAC = Join-Path $JAVA_HOME "bin\javac.exe"
$KEYTOOL = Join-Path $JAVA_HOME "bin\keytool.exe"
$AAPT = Join-Path $ROOT "tools\aapt2.exe"
$PY = "C:\Users\Lenovo\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
$SRC_HTML = "D:\DeepSeek\caucm2\" + [char]0x5237 + [char]0x9898 + ".html"
$APP = Join-Path $ROOT "app"
$OUT = Join-Path $ROOT "out"
$KS = Join-Path $ROOT "m2.keystore"
$KSPASS = "m2quiz123"
$KSALIAS = "m2"

if (-not (Test-Path $OUT)) { New-Item -ItemType Directory -Force $OUT | Out-Null }

Copy-Item $SRC_HTML (Join-Path $APP "assets\index.html") -Force

# keystore (once)
if (-not (Test-Path $KS)) {
    $ErrorActionPreference = "Continue"
    & $KEYTOOL -genkeypair -keystore $KS -storepass $KSPASS -keypass $KSPASS -alias $KSALIAS `
        -keyalg RSA -keysize 2048 -validity 10000 `
        -dname "CN=M2 Quiz, OU=Study, O=Local, L=Local, ST=Local, C=CN" 2>&1 | Out-Null
    $ErrorActionPreference = "Stop"
    if (-not (Test-Path $KS)) { throw "keytool failed" }
    Write-Host "keystore created"
}

& $PY -X utf8 (Join-Path $ROOT "patch_manifest.py") (Join-Path $APP "AndroidManifest.xml") $VersionCode $VersionName
if ($LASTEXITCODE -ne 0) { throw "manifest patch failed" }

& $AAPT compile --dir (Join-Path $APP "res") -o (Join-Path $ROOT "res.zip")
if ($LASTEXITCODE -ne 0) { throw "aapt2 compile failed" }

& $AAPT link -o (Join-Path $OUT "base.apk") -I (Join-Path $ROOT "android.jar") --manifest (Join-Path $APP "AndroidManifest.xml") -A (Join-Path $APP "assets") (Join-Path $ROOT "res.zip")
if ($LASTEXITCODE -ne 0) { throw "aapt2 link failed" }

$STUBCLS = Join-Path $ROOT "stubclasses"
New-Item -ItemType Directory -Force $STUBCLS | Out-Null
& $JAVAC -encoding UTF-8 --release 8 -d $STUBCLS (Join-Path $ROOT "stub\android\webkit\JavascriptInterface.java")
if ($LASTEXITCODE -ne 0) { throw "stub javac failed" }

$CLSDIR = Join-Path $ROOT "classes\com\m2\quiz"
New-Item -ItemType Directory -Force $CLSDIR | Out-Null
Get-ChildItem $CLSDIR -Filter *.class -ErrorAction SilentlyContinue | Remove-Item -Force
& $JAVAC -encoding UTF-8 --release 8 -classpath ((Join-Path $ROOT "android.jar") + ";" + $STUBCLS) -d (Join-Path $ROOT "classes") (Join-Path $APP "src\com\m2\quiz\MainActivity.java")
if ($LASTEXITCODE -ne 0) { throw "javac failed" }

$CLS = (Get-ChildItem (Join-Path $CLSDIR "*.class") | ForEach-Object { $_.FullName })
& $JAVA -cp (Join-Path $ROOT "r8.jar") com.android.tools.r8.D8 --min-api 21 --lib (Join-Path $ROOT "android.jar") --output (Join-Path $ROOT "dex") @CLS
if ($LASTEXITCODE -ne 0) { throw "d8 failed" }

& $PY (Join-Path $ROOT "merge.py") (Join-Path $OUT "base.apk") (Join-Path $ROOT "dex\classes.dex") (Join-Path $OUT "unsigned.apk")
if ($LASTEXITCODE -ne 0) { throw "merge failed" }

# compile signer/verifier once
$SIGNJAR = Join-Path $ROOT "signclasses"
$VERIFYJAR = Join-Path $ROOT "verifyclasses"
New-Item -ItemType Directory -Force $SIGNJAR, $VERIFYJAR | Out-Null
if (-not (Test-Path (Join-Path $SIGNJAR "Sign.class"))) {
    & $JAVAC -encoding UTF-8 -d $SIGNJAR -cp (Join-Path $ROOT "apksig.jar") (Join-Path $ROOT "Sign.java")
    & $JAVAC -encoding UTF-8 -d $VERIFYJAR -cp (Join-Path $ROOT "apksig.jar") (Join-Path $ROOT "Verify.java")
}

& $JAVA -cp ((Join-Path $ROOT "apksig.jar") + ";" + $SIGNJAR) Sign (Join-Path $OUT "unsigned.apk") (Join-Path $OUT "signed.apk") $KS $KSALIAS $KSPASS
if ($LASTEXITCODE -ne 0) { throw "sign failed" }

& $JAVA -cp ((Join-Path $ROOT "apksig.jar") + ";" + $VERIFYJAR) Verify (Join-Path $OUT "signed.apk")

& $AAPT dump badging (Join-Path $OUT "signed.apk") | Select-String -Pattern "^package:|^application-label|^sdkVersion|^targetSdkVersion|^launchable-activity"

& $PY (Join-Path $ROOT "chk.py") (Join-Path $OUT "signed.apk") $SRC_HTML
Get-Item (Join-Path $OUT "signed.apk") | Select-Object Name, Length
