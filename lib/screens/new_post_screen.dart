import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/auth_service.dart';
import '../services/media_upload_service.dart';
import '../services/firestore_service.dart';
import '../services/geocoding_service.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:path_provider/path_provider.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:io';

class NewPostScreen extends StatefulWidget {
  const NewPostScreen({super.key});

  @override
  State<NewPostScreen> createState() => _NewPostScreenState();
}

class _NewPostScreenState extends State<NewPostScreen> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  String _category = 'General';
  Uint8List? _mediaBytes;
  Uint8List? _thumbnailBytes;
  String? _mediaExtension;
  String _mediaType = 'image';
  bool _isSubmitting = false;

  final ImagePicker _picker = ImagePicker();

  final List<String> _categories = [
    'General',
    'News',
    'Job',
    'Event',
    'Emergency',
    'Business',
  ];

  Future<void> _pickMedia() async {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take Photo'),
              onTap: () async {
                Navigator.pop(context);
                final file = await _picker.pickImage(source: ImageSource.camera);
                _processMedia(file, 'image', 'jpg');
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose Image from Gallery'),
              onTap: () async {
                Navigator.pop(context);
                final file = await _picker.pickImage(source: ImageSource.gallery);
                _processMedia(file, 'image', 'jpg');
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Record Video'),
              onTap: () async {
                Navigator.pop(context);
                final file = await _picker.pickVideo(source: ImageSource.camera);
                _processMedia(file, 'video', 'mp4');
              },
            ),
            ListTile(
              leading: const Icon(Icons.video_library),
              title: const Text('Choose Video from Gallery'),
              onTap: () async {
                Navigator.pop(context);
                final file = await _picker.pickVideo(source: ImageSource.gallery);
                _processMedia(file, 'video', 'mp4');
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _processMedia(XFile? file, String type, String extension) async {
    if (file == null) return;
    final bytes = await file.readAsBytes();
    
    Uint8List? thumbnailData;
    if (type == 'video') {
      try {
        final tempDir = await getTemporaryDirectory();
        final path = await VideoThumbnail.thumbnailFile(
          video: file.path,
          thumbnailPath: tempDir.path,
          imageFormat: ImageFormat.JPEG,
          maxHeight: 640, 
          quality: 75,
        );
        if (path != null) {
          thumbnailData = await File(path).readAsBytes();
        }
      } catch (e) {
        debugPrint('Error generating thumbnail: $e');
      }
    }

    setState(() {
      _mediaBytes = bytes;
      _thumbnailBytes = thumbnailData;
      _mediaType = type;
      _mediaExtension = extension;
    });
  }

  Future<void> _submit() async {
    final user = AuthService.currentUser;
    if (user == null) return;

    if (_titleController.text.trim().isEmpty ||
        _bodyController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Title and description are required')),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      // 1. Get Location
      bool serviceEnabled;
      LocationPermission permission;

      serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw Exception('Location services are disabled.');
      }

      permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          throw Exception('Location permissions are denied');
        }
      }

      if (permission == LocationPermission.deniedForever) {
        throw Exception(
            'Location permissions are permanently denied, we cannot request permissions.');
      }

      final position = await Geolocator.getCurrentPosition();
      
      
      // 2. Get Place info
      String? city;
      String? country;
      
      try {
        final place = await GeocodingService.getPlace(
          position.latitude, 
          position.longitude
        );
        
        city = place['city'];
        country = place['country'];
      } catch (e) {
        debugPrint('Geocoding failed: $e');
      }
      
      // Default to "Unknown" if not found, or strict error? 
      // Requirement: "App detects City, Area"
      if (city == null || country == null) {
         // Fallback or error? Let's proceed with empty/null and handle in backend/UI
         // But logic depends on it.
         city = city ?? 'Unknown';
         country = country ?? 'Unknown';
      }

      String? mediaUrl;
      String? thumbnailUrl;

      if (_mediaBytes != null) {
        mediaUrl = await MediaUploadService.uploadPostMedia(
          postId: user.uid, // Backend can still generate its own final key/name.
          data: _mediaBytes!,
          fileExtension: _mediaExtension ?? 'jpg',
          mediaType: _mediaType,
        );

        if (_mediaType == 'video' && _thumbnailBytes != null) {
             thumbnailUrl = await MediaUploadService.uploadPostMedia(
                postId: user.uid,
                data: _thumbnailBytes!,
                fileExtension: 'jpg',
                mediaType: 'image', // Treat thumbnail as image
             );
        }
      }

      String? authorProfileImage = user.photoURL;
      
      // Fallback: If auth photo is null (rare but possible), fetch from Firestore profile
      if (authorProfileImage == null) {
        final userProfile = await FirestoreService.getUserProfile(user.uid);
        authorProfileImage = userProfile?.profileImageUrl;
      }

      await FirestoreService.createPost(
        authorId: user.uid,
        authorName: user.displayName ?? user.email ?? 'Creator',
        authorProfileImage: authorProfileImage,
        title: _titleController.text.trim(),
        body: _bodyController.text.trim(),
        scope: 'local', // Deprecated but required by legacy code if accessed
        latitude: position.latitude,
        longitude: position.longitude,
        city: city,
        country: country,
        category: _category,
        mediaUrl: mediaUrl,
        mediaType: _mediaType,
        thumbnailUrl: thumbnailUrl,
      );

      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.toString()}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('New Post'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Content title',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _bodyController,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Description',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
              ),
              items: _categories.map((c) {
                return DropdownMenuItem(
                  value: c,
                  child: Text(c),
                );
              }).toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _category = val);
                }
              },
            ),
            const SizedBox(height: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _pickMedia,
                    icon: const Icon(Icons.add_a_photo),
                    label: const Text('Add Media'),
                  ),
                ),
                const SizedBox(height: 8),
                if (_mediaBytes != null)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                         Icon(
                          _mediaType == 'video' ? Icons.videocam : Icons.image,
                          color: Colors.blue,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${_mediaType == 'image' ? 'Image' : 'Video'} selected',
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            setState(() {
                              _mediaBytes = null;
                              _mediaType = 'image';
                            });
                          },
                        )
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submit,
                child: _isSubmitting
                    ? const CircularProgressIndicator(
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white),
                      )
                    : const Text('Publish'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
