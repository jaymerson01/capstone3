import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:community_safety_app/core/config/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'camera_service.dart';

class CameraServiceImpl implements CameraService {
  final ImagePicker _picker;
  final http.Client _httpClient;

  /// Upload the file's bytes instead of streaming it from disk. Browsers have
  /// no file paths (a picked file is only a blob: URL), so this is on for web.
  final bool uploadFromBytes;

  /// On web, what the picker returned for each blob: URL, so uploads and size
  /// checks can still read the file's name, bytes and size.
  final Map<String, ({XFile file, int size})> _webPicks = {};

  CameraServiceImpl({
    ImagePicker? picker,
    http.Client? httpClient,
    this.uploadFromBytes = kIsWeb,
  })  : _picker = picker ?? ImagePicker(),
        _httpClient = httpClient ?? http.Client();

  Future<File?> _keep(XFile? picked) async {
    if (picked == null) return null;
    if (kIsWeb) {
      _webPicks[picked.path] = (file: picked, size: await picked.length());
    }
    return File(picked.path);
  }

  @override
  Future<File?> pickImageFromGallery() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 80,
    );
    return _keep(pickedFile);
  }

  @override
  Future<File?> pickImageFromCamera() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 80,
    );
    return _keep(pickedFile);
  }

  @override
  Future<File?> pickVideoFromGallery() async {
    final XFile? pickedFile = await _picker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(seconds: 30),
    );
    return _keep(pickedFile);
  }

  @override
  Future<File?> pickVideoFromCamera({
    Duration maxDuration = const Duration(seconds: 30),
  }) async {
    final XFile? pickedFile = await _picker.pickVideo(
      source: ImageSource.camera,
      maxDuration: maxDuration,
    );
    return _keep(pickedFile);
  }

  @override
  double getFileSizeInMB(File file) {
    try {
      final bytes = kIsWeb ? _webPicks[file.path]?.size ?? 0 : file.lengthSync();
      return bytes / (1024 * 1024);
    } catch (_) {
      return 0.0;
    }
  }

  @override
  Future<String> uploadImage(File imageFile) async {
    return _uploadToCloudinary(imageFile, isVideo: false);
  }

  @override
  Future<String> uploadVideo(File videoFile) async {
    return _uploadToCloudinary(videoFile, isVideo: true);
  }

  Future<String> _uploadToCloudinary(File file, {required bool isVideo}) async {
    const cloudName = AppConfig.cloudinaryCloudName;
    const uploadPreset = AppConfig.cloudinaryUploadPreset;

    const maxRetries = 3;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        final part = await _filePart(file, isVideo: isVideo);
        final fileSizeKB = (part.length / 1024).toStringAsFixed(1);
        debugPrint(
            "Uploading ${isVideo ? 'video' : 'image'} ($fileSizeKB KB) to Cloudinary ($cloudName) [Attempt $attempt/$maxRetries]...");

        final uri = Uri.parse(
          'https://api.cloudinary.com/v1_1/$cloudName/auto/upload',
        );

        final request = http.MultipartRequest('POST', uri)
          ..fields['upload_preset'] = uploadPreset
          ..fields['folder'] = isVideo ? 'resq_videos' : 'resq_photos'
          ..files.add(part);

        final streamedResponse = await _httpClient.send(request).timeout(
              Duration(seconds: isVideo ? 120 : 60),
            );

        final response = await http.Response.fromStream(streamedResponse);

        if (response.statusCode == 200 || response.statusCode == 201) {
          final Map<String, dynamic> data = jsonDecode(response.body);
          final secureUrl = data['secure_url'] as String?;
          if (secureUrl != null && secureUrl.isNotEmpty) {
            // If it's a video, ensure Cloudinary serves universal H.264 MP4 so that all browsers and desktop players can decode it
            final finalUrl = (isVideo &&
                    secureUrl.contains('/video/upload/') &&
                    !secureUrl.contains('/vc_h264'))
                ? secureUrl.replaceFirst('/video/upload/', '/video/upload/vc_h264,f_mp4/')
                : secureUrl;
            debugPrint("Cloudinary upload SUCCESS: $finalUrl");
            return finalUrl;
          }
        }
        debugPrint(
            "Cloudinary upload failed (HTTP ${response.statusCode}): ${response.body}");
        if (attempt < maxRetries) {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
      } catch (e) {
        debugPrint("Cloudinary upload attempt $attempt error: $e");
        if (attempt < maxRetries) {
          debugPrint("Retrying Cloudinary upload in 1.5s...");
          await Future.delayed(const Duration(milliseconds: 1500));
        } else {
          // Graceful offline fallback after all retries exhausted
          return file.uri.toString();
        }
      }
    }
    return file.uri.toString();
  }

  Future<http.MultipartFile> _filePart(File file, {required bool isVideo}) async {
    if (isVideo && !uploadFromBytes) {
      return http.MultipartFile.fromPath('file', file.path);
    }

    final Uint8List rawBytes;
    final String filename;
    if (!uploadFromBytes) {
      rawBytes = await file.readAsBytes();
      final parts = file.path.split(RegExp(r'[/\\]'));
      filename = parts.isNotEmpty && parts.last.isNotEmpty ? parts.last : 'evidence';
    } else {
      final picked = _webPicks[file.path]?.file ?? XFile(file.path);
      rawBytes = await picked.readAsBytes();
      final rawName = picked.name;
      final parts = rawName.split(RegExp(r'[/\\]'));
      final cleanName = parts.isNotEmpty ? parts.last : '';
      filename = cleanName.isNotEmpty ? cleanName : 'evidence';
    }

    final payloadBytes = isVideo ? rawBytes : stripJpegExif(rawBytes);
    // Cloudinary only treats the part as an upload when it has a filename.
    return http.MultipartFile.fromBytes(
      'file',
      payloadBytes,
      filename: filename,
    );
  }

  /// Strips APP1 (EXIF/GPS/XMP, 0xFFE1) and APP13 (IPTC, 0xFFED) metadata
  /// segments from JPEG payloads before upload so reporter GPS coordinates
  /// and device details are never leaked in stored evidence photos.
  @visibleForTesting
  static Uint8List stripJpegExif(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
      return bytes;
    }

    final out = BytesBuilder(copy: false)..add([0xFF, 0xD8]);
    int pos = 2;

    while (pos + 1 < bytes.length) {
      if (bytes[pos] != 0xFF) {
        out.add(bytes.sublist(pos));
        return out.toBytes();
      }

      // Skip fill bytes (0xFF padding)
      while (pos + 1 < bytes.length && bytes[pos + 1] == 0xFF) {
        pos++;
      }
      if (pos + 1 >= bytes.length) {
        out.add(bytes.sublist(pos));
        return out.toBytes();
      }

      final marker = bytes[pos + 1];

      // Start of Scan (0xDA) or End of Image (0xD9): copy remainder verbatim
      if (marker == 0xDA || marker == 0xD9) {
        out.add(bytes.sublist(pos));
        return out.toBytes();
      }

      // Standalone markers without length (TEM=0x01, RST0..RST7=0xD0..0xD7)
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        out.add([0xFF, marker]);
        pos += 2;
        continue;
      }

      if (pos + 3 >= bytes.length) {
        out.add(bytes.sublist(pos));
        return out.toBytes();
      }

      final segmentLength = (bytes[pos + 2] << 8) | bytes[pos + 3];
      if (segmentLength < 2 || pos + 2 + segmentLength > bytes.length) {
        out.add(bytes.sublist(pos));
        return out.toBytes();
      }

      // Drop APP1 (EXIF/XMP) and APP13 (IPTC) metadata blocks
      if (marker == 0xE1 || marker == 0xED) {
        pos += 2 + segmentLength;
        continue;
      }

      out.add(bytes.sublist(pos, pos + 2 + segmentLength));
      pos += 2 + segmentLength;
    }

    return out.toBytes();
  }
}
