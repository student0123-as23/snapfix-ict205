import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  bool firebaseReady = false;
  try {
    await Firebase.initializeApp();
    firebaseReady = true;
  } catch (_) {
    firebaseReady = false;
  }
  runApp(SnapFixApp(firebaseReady: firebaseReady));
}

class SnapFixApp extends StatelessWidget {
  final bool firebaseReady;
  const SnapFixApp({super.key, required this.firebaseReady});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SnapFix',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1565C0)),
        useMaterial3: true,
      ),
      home: _AuthGate(firebaseReady: firebaseReady),
    );
  }
}

class _AuthGate extends StatefulWidget {
  final bool firebaseReady;
  const _AuthGate({required this.firebaseReady});

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _guestMode = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.firebaseReady || _guestMode) {
      return SnapFixHomeShell(
        firebaseReady: widget.firebaseReady,
        guestMode: true,
        onSignOut: () async {
          if (mounted) setState(() => _guestMode = false);
        },
      );
    }

    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data != null) {
          return SnapFixHomeShell(
            firebaseReady: true,
            guestMode: false,
            onSignOut: () => FirebaseAuth.instance.signOut(),
          );
        }
        return _AuthScreen(
          onContinueGuest: () => setState(() => _guestMode = true),
        );
      },
    );
  }
}

class _AuthScreen extends StatefulWidget {
  final VoidCallback onContinueGuest;
  const _AuthScreen({required this.onContinueGuest});

  @override
  State<_AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<_AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = _email.text.trim();
      final password = _password.text.trim();
      if (_register) {
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Authentication error');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SnapFix — Sign In')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.build_circle, size: 64, color: Color(0xFF1565C0)),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'Civic Issue Reporting',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(
              _busy ? 'Please wait...' : (_register ? 'Register' : 'Sign In'),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _register = !_register),
            child: Text(
              _register
                  ? 'Already have an account? Sign in'
                  : 'Need an account? Register',
            ),
          ),
          const Divider(height: 28),
          OutlinedButton(
            onPressed: widget.onContinueGuest,
            child: const Text('Continue in Demo / Offline Mode'),
          ),
        ],
      ),
    );
  }
}

class SnapFixHomeShell extends StatefulWidget {
  final bool firebaseReady;
  final bool guestMode;
  final Future<void> Function() onSignOut;

  const SnapFixHomeShell({
    super.key,
    required this.firebaseReady,
    required this.guestMode,
    required this.onSignOut,
  });

  @override
  State<SnapFixHomeShell> createState() => _SnapFixHomeShellState();
}

class _SnapFixHomeShellState extends State<SnapFixHomeShell> {
  int _index = 0;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _notes = TextEditingController();

  String _category = 'Road / Pothole';
  String _coords = 'Tap refresh to fetch GPS';
  bool _loadingGps = false;
  bool _submitting = false;
  File? _imageFile;

  final _localReports = [
    {
      'code': '#SF-104',
      'category': 'Road / Pothole',
      'description': 'Deep pothole near main intersection',
      'status': 'Pending Review',
      'coords': '31.5204, 74.3587',
    },
  ];

  bool get _useCloud => widget.firebaseReady && !widget.guestMode;

  @override
  void initState() {
    super.initState();
    _fetchGps();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _fetchGps() async {
    setState(() => _loadingGps = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (mounted) setState(() => _coords = 'Location services off');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => _coords = 'Location permission denied');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (mounted) {
        setState(() {
          _coords =
              '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _coords = 'GPS error: $e');
    } finally {
      if (mounted) setState(() => _loadingGps = false);
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(source: source, imageQuality: 75);
      if (picked != null && mounted) {
        setState(() => _imageFile = File(picked.path));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Camera/Gallery error: $e')),
      );
    }
  }

  Future<void> _submitReport() async {
    setState(() => _submitting = true);
    final code = '#SF-${DateTime.now().millisecondsSinceEpoch % 900 + 100}';
    final payload = <String, dynamic>{
      'code': code,
      'category': _category,
      'description': _notes.text.trim().isEmpty
          ? 'Reported via SnapFix mobile app'
          : _notes.text.trim(),
      'status': 'Pending Review',
      'coords': _coords,
      'hasPhoto': _imageFile != null,
    };

    String message = 'Saved $code locally';
    if (_useCloud) {
      try {
        await FirebaseFirestore.instance.collection('reports').add({
          ...payload,
          'uid': FirebaseAuth.instance.currentUser?.uid,
          'createdAt': FieldValue.serverTimestamp(),
        });
        message = 'Submitted $code to Firestore';
      } catch (e) {
        _localReports.insert(0, payload.map((k, v) => MapEntry(k, '$v')));
        message = 'Firestore fallback (saved locally): $e';
      }
    } else {
      _localReports.insert(0, payload.map((k, v) => MapEntry(k, '$v')));
    }

    if (!mounted) return;
    setState(() {
      _notes.clear();
      _imageFile = null;
      _submitting = false;
      _index = 3;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, dynamic> _docMap(QueryDocumentSnapshot doc) {
    final raw = doc.data();
    return raw is Map<String, dynamic> ? raw : <String, dynamic>{};
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Home', 'Snap Issue', 'Map', 'My Reports', 'Profile'];
    final user = FirebaseAuth.instance.currentUser;

    final pages = [
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(
                _useCloud ? Icons.cloud_done : Icons.cloud_off,
                color: _useCloud ? Colors.green : Colors.orange,
              ),
              title: const Text('Backend Status'),
              subtitle: Text(
                _useCloud
                    ? 'Connected (${user?.email ?? 'Authenticated'})'
                    : (widget.firebaseReady ? 'Demo / Guest Mode' : 'Offline'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => setState(() => _index = 1),
            icon: const Icon(Icons.camera_alt),
            label: const Text('Report a Civic Issue'),
          ),
          const SizedBox(height: 16),
          const Text(
            'Recent Reports',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (_useCloud)
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('reports')
                  .orderBy('createdAt', descending: true)
                  .limit(5)
                  .snapshots(),
              builder: (context, snap) {
                final docs = snap.data?.docs ?? [];
                if (docs.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No cloud reports yet')),
                  );
                }
                return Column(
                  children: docs.map((doc) {
                    final r = _docMap(doc);
                    return Card(
                      child: ListTile(
                        title: Text("${r['code'] ?? '#SF'} • ${r['category'] ?? ''}"),
                        subtitle: Text("${r['status'] ?? 'Pending'} • ${r['coords'] ?? ''}"),
                      ),
                    );
                  }).toList(),
                );
              },
            )
          else
            ..._localReports.map(
              (r) => Card(
                child: ListTile(
                  title: Text("${r['code']} • ${r['category']}"),
                  subtitle: Text("${r['status']} • ${r['coords']}"),
                ),
              ),
            ),
        ],
      ),
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            height: 180,
            decoration: BoxDecoration(
              color: Colors.black12,
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: _imageFile != null
                ? Image.file(_imageFile!, fit: BoxFit.cover)
                : const Center(child: Icon(Icons.add_a_photo, size: 48)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickPhoto(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Camera'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Gallery'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.my_location),
            title: const Text('GPS Location'),
            subtitle: Text(_coords),
            trailing: _loadingGps
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _fetchGps,
                  ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _category,
            items: const [
              DropdownMenuItem(value: 'Road / Pothole', child: Text('Road / Pothole')),
              DropdownMenuItem(value: 'Streetlight', child: Text('Streetlight')),
              DropdownMenuItem(value: 'Drainage', child: Text('Drainage')),
              DropdownMenuItem(value: 'Garbage', child: Text('Garbage')),
            ],
            onChanged: (v) => setState(() => _category = v ?? _category),
            decoration: const InputDecoration(
              labelText: 'Issue Category',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Description',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _submitting ? null : _submitReport,
            child: Text(_submitting ? 'Submitting...' : 'Submit Report'),
          ),
        ],
      ),
      ListView(
        padding: const EdgeInsets.all(16),
        children: _localReports
            .map(
              (r) => Card(
                child: ListTile(
                  leading: const Icon(Icons.pin_drop, color: Colors.redAccent),
                  title: Text("${r['code']} — ${r['category']}"),
                  subtitle: Text("GPS: ${r['coords']}"),
                ),
              ),
            )
            .toList(),
      ),
      _useCloud
          ? StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('reports')
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, snap) {
                final docs = snap.data?.docs ?? [];
                if (docs.isEmpty) {
                  return const Center(child: Text('No Firestore reports yet.'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final r = _docMap(docs[i]);
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.assignment),
                        title: Text("${r['code'] ?? '#SF'} • ${r['category'] ?? ''}"),
                        subtitle: Text(
                          "${r['description'] ?? ''}\nStatus: ${r['status'] ?? 'Pending'}",
                        ),
                        isThreeLine: true,
                      ),
                    );
                  },
                );
              },
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _localReports.length,
              itemBuilder: (context, i) {
                final r = _localReports[i];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.assignment),
                    title: Text("${r['code']} • ${r['category']}"),
                    subtitle: Text("${r['description']}\nStatus: ${r['status']}"),
                    isThreeLine: true,
                  ),
                );
              },
            ),
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CircleAvatar(radius: 36, child: Icon(Icons.person, size: 36)),
          const SizedBox(height: 12),
          Center(
            child: Text(
              user?.email ?? (widget.guestMode ? 'Demo / Guest User' : 'ICT205 Citizen User'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 20),
          const ListTile(title: Text('Package'), subtitle: Text('com.snapfix.ict205')),
          ListTile(
            title: const Text('Backend'),
            subtitle: Text(_useCloud ? 'Firestore + Auth' : 'Local / Demo Mode'),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout),
            label: Text(widget.guestMode ? 'Exit Demo Mode' : 'Sign Out'),
          ),
        ],
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text('SnapFix — ${titles[_index]}')),
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.camera_alt), label: 'Snap'),
          NavigationDestination(icon: Icon(Icons.map), label: 'Map'),
          NavigationDestination(icon: Icon(Icons.assignment), label: 'Reports'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}
