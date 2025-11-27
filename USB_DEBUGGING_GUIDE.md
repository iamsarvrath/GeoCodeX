# 📱 USB Debugging Guide - Testing GeoCodeX on Android Phone

## 🚀 Quick Start Checklist

- [ ] Enable USB Debugging on phone
- [ ] Install USB drivers (if needed)
- [ ] Connect phone via USB
- [ ] Start relay server
- [ ] Run app on phone
- [ ] Test all features

---

## 📋 Step-by-Step Setup

### Step 1: Enable Developer Options on Android Phone

1. **Open Settings** on your Android phone
2. **Go to "About Phone"** (or "About Device")
3. **Find "Build Number"** (usually at the bottom)
4. **Tap "Build Number" 7 times** rapidly
5. You'll see a message: **"You are now a developer!"**

### Step 2: Enable USB Debugging

1. **Go back to Settings**
2. **Find "Developer Options"** (usually in System or Advanced settings)
3. **Toggle "Developer Options" ON**
4. **Enable "USB Debugging"**
5. **Enable "Install via USB"** (optional, for easier testing)

### Step 3: Connect Phone to Computer

1. **Connect your phone** to computer via USB cable
2. **Select "File Transfer" or "MTP"** mode on phone (not "Charging only")
3. **Allow USB Debugging** when prompted on phone
   - Check "Always allow from this computer"
   - Tap "OK"

### Step 4: Verify Connection

Open PowerShell/Command Prompt and run:

```bash
flutter devices
```

**Expected Output:**
```
Found 2 connected devices:
  SM G973F (mobile) • 1234567890ABCDEF • android-arm64 • Android 13 (API 33)
  Windows (desktop) • windows         • windows-x64    • Microsoft Windows
```

If you see your phone listed, you're ready! ✅

---

## 🔧 Troubleshooting Connection Issues

### Issue 1: Phone Not Detected

**Solution 1: Install USB Drivers**
- **Samsung**: Download Samsung USB Driver
- **Google Pixel**: Usually works automatically
- **Other brands**: Search "[Brand] USB Driver" and install

**Solution 2: Try Different USB Cable/Port**
- Use original USB cable
- Try different USB port on computer
- Avoid USB hubs

**Solution 3: Restart ADB**
```bash
adb kill-server
adb start-server
adb devices
```

### Issue 2: "Unauthorized" Device

**Solution:**
1. Disconnect phone
2. Run: `adb kill-server`
3. Reconnect phone
4. Accept USB debugging prompt on phone

### Issue 3: Multiple Devices Detected

**Solution:** Specify device ID:
```bash
flutter run -d <device-id>
```

---

## 🎯 Complete Testing Procedure

### Phase 1: Setup (5 minutes)

#### 1.1 Start Relay Server

```bash
# Open new terminal
cd d:\EDI\relay_server
node server.js
```

**Expected Output:**
```
WebSocket server running on port 8080
```

#### 1.2 Update Network Configuration

1. **Find your computer's IP address:**
   ```bash
   ipconfig
   ```
   Look for "IPv4 Address" (e.g., 192.168.1.114)

2. **Update `lib/config/network_config.dart`:**
   ```dart
   static const String serverIp = '192.168.1.114'; // Your IP here
   ```

3. **Ensure phone is on SAME WiFi network** as computer

#### 1.3 Build and Run App

```bash
# From project root
cd d:\EDI
flutter run -d <your-device-id>
```

**Wait for:** "Flutter run key commands" message

---

### Phase 2: Authentication Testing (5 minutes)

#### Test 2.1: Register New User
1. ✅ Tap "Register"
2. ✅ Enter username: "testuser1"
3. ✅ Enter password: "Test@123"
4. ✅ Select role: "Rescuer"
5. ✅ Tap "Register"
6. ✅ **Expected:** Redirects to map screen

#### Test 2.2: Logout and Login
1. ✅ Tap menu (☰) → Logout
2. ✅ Login with same credentials
3. ✅ **Expected:** Successful login

#### Test 2.3: Session Persistence
1. ✅ Close app completely (swipe away from recents)
2. ✅ Reopen app
3. ✅ **Expected:** Auto-login to map screen

---

### Phase 3: Location & Map Testing (10 minutes)

#### Test 3.1: GPS Location
1. ✅ Grant location permission when prompted
2. ✅ Wait for GPS lock (blue diamond marker appears)
3. ✅ **Check:** Location accuracy in notification
4. ✅ **Expected:** Accuracy < 50m

#### Test 3.2: Map Controls
1. ✅ Pinch to zoom in/out
2. ✅ Pan map in all directions
3. ✅ Tap "My Location" FAB (bottom-right)
4. ✅ **Expected:** Map centers on your location

#### Test 3.3: Grid Overlay (Rescuer Only)
1. ✅ Zoom to level 15+
2. ✅ Tap "Show Grid" FAB
3. ✅ **Expected:** White grid appears
4. ✅ Zoom in/out to see grid adapt
5. ✅ Tap "Hide Grid"

---

### Phase 4: Peer Sync Testing (15 minutes)

**Requirements:** 2 Android devices OR 1 Android + 1 Windows

#### Test 4.1: Single Device Connection
1. ✅ Check app bar for sync badge
2. ✅ **Expected:** Green badge with "0" (no peers yet)
3. ✅ **If red badge:** Server not running or wrong IP

#### Test 4.2: Two Device Sync
**Device 1 (Rescuer):**
1. ✅ Login as "rescuer1"
2. ✅ Note your geocode

**Device 2 (Victim):**
1. ✅ Login as "victim1"
2. ✅ Wait 5 seconds

**Both Devices:**
1. ✅ **Expected:** See each other's markers
2. ✅ **Device 1:** Blue marker for rescuer1
3. ✅ **Device 2:** Red marker for victim1
4. ✅ Move one device, watch marker update on other

#### Test 4.3: Peer Marker Interaction
1. ✅ Tap on peer marker
2. ✅ **Expected:** Bottom sheet with peer info
3. ✅ Check geocode displayed
4. ✅ Try "Send Message" button

---

### Phase 5: Voice Assistant Testing (10 minutes)

#### Test 5.1: Voice Recognition
1. ✅ Tap microphone icon (app bar)
2. ✅ Grant microphone permission
3. ✅ **Expected:** Listening dialog appears

#### Test 5.2: Voice Commands
Try these commands one by one:

1. ✅ **"Zoom in"** → Map zooms in, TTS confirms
2. ✅ **"Zoom out"** → Map zooms out
3. ✅ **"Center on my location"** → Map centers
4. ✅ **"Show grid"** (rescuer) → Grid appears
5. ✅ **"Hide grid"** → Grid disappears

#### Test 5.3: TTS Feedback
1. ✅ Listen for voice responses
2. ✅ **Expected:** Natural speech rate (not too slow)
3. ✅ **Expected:** Responses within 2 seconds

---

### Phase 6: SOS Workflow Testing (10 minutes)

**Use 2 devices for this test**

#### Test 6.1: SOS Activation (Victim)
**Device 2 (Victim):**
1. ✅ Tap "Send SOS" FAB (red button)
2. ✅ **Expected:** Button turns green, says "Stop SOS"
3. ✅ **Expected:** TTS says "SOS activated"

**Device 1 (Rescuer):**
1. ✅ **Expected:** Red alert popup appears
2. ✅ **Expected:** TTS announces SOS
3. ✅ **Expected:** Red pulsing marker at victim location

#### Test 6.2: SOS with Geocode
**Device 2 (Victim):**
1. ✅ Tap rescuer marker
2. ✅ Tap "Send SOS with GeoCode"
3. ✅ **Expected:** Confirmation dialog with geocode

#### Test 6.3: SOS Resolution
**Device 2 (Victim):**
1. ✅ Tap "Stop SOS"
2. ✅ **Expected:** Button returns to red "Send SOS"

**Device 1 (Rescuer):**
1. ✅ **Expected:** SOS marker disappears

---

### Phase 7: Chat Testing (5 minutes)

#### Test 7.1: Send Message
**Device 1:**
1. ✅ Tap chat icon (app bar)
2. ✅ Select "victim1"
3. ✅ Type: "Hello, can you hear me?"
4. ✅ Tap send

**Device 2:**
1. ✅ **Expected:** Red badge on chat icon
2. ✅ Open chat
3. ✅ **Expected:** Message received

#### Test 7.2: Chatbot
1. ✅ Chat with "GeoCodeX Bot"
2. ✅ Ask: "How do I send SOS?"
3. ✅ **Expected:** Bot provides instructions

---

### Phase 8: Geocode Testing (5 minutes)

#### Test 8.1: View Geocode
1. ✅ Check your current geocode (in peer marker or bottom sheet)
2. ✅ **Expected:** 5-character code (e.g., "A1B2C")

#### Test 8.2: Search Geocode (Rescuer)
1. ✅ Enter geocode in search box
2. ✅ Tap "Locate Code"
3. ✅ **Expected:** Map centers on code location
4. ✅ **Expected:** Yellow highlight on cell

#### Test 8.3: Geocode Consistency
1. ✅ Note geocode at current location
2. ✅ Move 50m away
3. ✅ Return to original location
4. ✅ **Expected:** Same geocode

---

## 📊 Monitoring & Debugging

### View Logs in Real-Time

**Terminal 1 (App Logs):**
```bash
flutter logs
```

**Terminal 2 (Server Logs):**
```bash
# In relay_server directory
node server.js
```

### Common Log Messages

**✅ Good Signs:**
```
[PeerSync] Connecting to ws://192.168.1.114:8080/ws...
[PeerSync] Connected
[VoiceAssistant] Speaking: Zoomed in
[Location] GPS accuracy: 12.5m
```

**❌ Warning Signs:**
```
[PeerSync] Connection error: Failed to connect
[VoiceAssistant] TTS not available on this device
[Location] Location permission denied
```

### Debug Overlay (Rescuer Mode)

1. ✅ Tap debug icon (if available)
2. ✅ View:
   - Active peers count
   - Connection status
   - Recent logs
   - Network state

---

## 🐛 Common Issues & Solutions

### Issue 1: App Crashes on Startup

**Check:**
```bash
flutter logs | grep -i error
```

**Common Causes:**
- Database corruption → Clear app data
- Permission issues → Reinstall app

**Solution:**
```bash
flutter clean
flutter pub get
flutter run
```

### Issue 2: Location Not Working

**Check:**
1. ✅ Location permission granted?
2. ✅ GPS enabled on phone?
3. ✅ Are you outdoors or near window?

**Solution:**
- Go to Settings → Apps → GeoCodeX → Permissions
- Enable Location (Allow all the time)

### Issue 3: Peer Sync Not Working

**Check:**
1. ✅ Server running? (Check terminal)
2. ✅ Correct IP in `network_config.dart`?
3. ✅ Phone on same WiFi as computer?

**Solution:**
```bash
# On computer
ipconfig  # Note IPv4 address

# Update network_config.dart with correct IP
# Restart app
flutter run
```

### Issue 4: Voice Commands Not Working

**Check:**
1. ✅ Microphone permission granted?
2. ✅ Speak clearly and loudly
3. ✅ Check supported commands (say "help")

**Solution:**
- Settings → Apps → GeoCodeX → Permissions
- Enable Microphone

### Issue 5: TTS Not Speaking

**Expected on:**
- ❌ Windows (TTS disabled)

**Check on Android:**
1. ✅ Phone volume not muted
2. ✅ TTS engine installed (Google Text-to-Speech)

**Solution:**
- Settings → Accessibility → Text-to-Speech
- Install Google TTS if missing

---

## 📈 Performance Monitoring

### Check Memory Usage

```bash
# While app is running
adb shell dumpsys meminfo com.geocodex.app
```

**Expected:** < 200 MB

### Check CPU Usage

```bash
adb shell top | grep geocodex
```

**Expected:** < 30% CPU

### Check Network Traffic

**In Flutter DevTools:**
1. Open DevTools: `flutter pub global run devtools`
2. Go to Network tab
3. Monitor WebSocket traffic

---

## ✅ Testing Checklist

### Critical Features (Must Work)
- [ ] User registration
- [ ] User login
- [ ] GPS location tracking
- [ ] Map rendering
- [ ] Peer sync connection
- [ ] Peer marker display
- [ ] Voice commands (STT)
- [ ] SOS activation
- [ ] Chat messaging

### Important Features (Should Work)
- [ ] TTS feedback (Android only)
- [ ] Grid overlay
- [ ] Geocode search
- [ ] Session persistence
- [ ] Background location
- [ ] SOS broadcast
- [ ] Chatbot

### Nice-to-Have (Can Have Issues)
- [ ] Voice dialog animations
- [ ] Marker animations
- [ ] Debug overlay
- [ ] Network reconnection

---

## 🎯 Success Criteria

### ✅ App is Working If:
1. ✅ Registers and logs in successfully
2. ✅ Shows your location on map
3. ✅ Connects to server (green badge)
4. ✅ Sees other peers (if available)
5. ✅ Voice commands work
6. ✅ SOS can be activated
7. ✅ Chat messages send/receive

### ⚠️ Needs Attention If:
1. ⚠️ Red sync badge (server issue)
2. ⚠️ No location marker (permission issue)
3. ⚠️ Voice commands not recognized
4. ⚠️ App crashes frequently
5. ⚠️ High battery drain

---

## 📝 Test Report Template

After testing, fill this out:

```markdown
# GeoCodeX Test Report

**Date:** 2025-11-26
**Device:** [Phone model]
**Android Version:** [e.g., Android 13]
**Tester:** [Your name]

## Test Results

### Authentication
- [ ] Registration: PASS / FAIL
- [ ] Login: PASS / FAIL
- [ ] Session: PASS / FAIL

### Location & Map
- [ ] GPS Lock: PASS / FAIL
- [ ] Map Controls: PASS / FAIL
- [ ] Grid Overlay: PASS / FAIL

### Peer Sync
- [ ] Connection: PASS / FAIL
- [ ] Peer Discovery: PASS / FAIL
- [ ] Real-time Updates: PASS / FAIL

### Voice Assistant
- [ ] STT: PASS / FAIL
- [ ] TTS: PASS / FAIL
- [ ] Commands: PASS / FAIL

### SOS Workflow
- [ ] Activation: PASS / FAIL
- [ ] Broadcast: PASS / FAIL
- [ ] Resolution: PASS / FAIL

### Chat
- [ ] Send: PASS / FAIL
- [ ] Receive: PASS / FAIL
- [ ] Chatbot: PASS / FAIL

## Issues Found
1. [Issue description]
2. [Issue description]

## Overall Status
✅ PASS / ❌ FAIL

## Notes
[Any additional observations]
```

---

## 🚀 Quick Commands Reference

```bash
# Check connected devices
flutter devices

# Run on specific device
flutter run -d <device-id>

# View logs
flutter logs

# Hot reload (while app running)
Press 'r' in terminal

# Hot restart
Press 'R' in terminal

# Clear and rebuild
flutter clean && flutter pub get && flutter run

# Check ADB devices
adb devices

# Restart ADB
adb kill-server && adb start-server

# Install APK manually
flutter build apk
adb install build/app/outputs/flutter-apk/app-release.apk
```

---

**Estimated Total Testing Time:** 60-90 minutes  
**Recommended:** Test with 2 devices for full feature coverage  
**Next Step:** Start with Phase 1 (Setup) and work through systematically
