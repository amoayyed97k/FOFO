import 'dart:async';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Mesh audio room. Suitable for small rooms only; production-scale rooms
/// should use an SFU provider (Agora/LiveKit/100ms) and TURN credentials.
class FofoVoiceRoom {
  FofoVoiceRoom({required this.roomId, SupabaseClient? client})
      : _db = client ?? Supabase.instance.client;
  final String roomId;
  final SupabaseClient _db;
  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, MediaStream> _remoteStreams = {};
  MediaStream? _localStream;
  RealtimeChannel? _channel;
  bool _closed = false;
  bool _muted = false;
  bool get isMuted => _muted;
  int get participantCount => _peers.length + 1;
  final _participants = StreamController<int>.broadcast();
  Stream<int> get participantChanges => _participants.stream;

  Future<void> join() async {
    final user = _db.auth.currentUser;
    if (user == null) throw StateError('يجب تسجيل الدخول أولاً');
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true},
      'video': false,
    });
    _channel = _db.channel('fofo-voice-$roomId',
      opts: const RealtimeChannelConfig(self: false, private: true));
    _channel!
      .onBroadcast(event: 'voice_signal', callback: (payload) {
        unawaited(_handleSignal(payload));
      })
      .onBroadcast(event: 'voice_join', callback: (payload) {
        final peerId = payload['user_id'] as String?;
        if (peerId != null && peerId != user.id && user.id.compareTo(peerId) < 0) {
          unawaited(_makeOffer(peerId));
        }
      })
      .subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed) {
          unawaited(_channel!.sendBroadcastMessage(event: 'voice_join',
            payload: {'user_id': user.id}));
        }
      });
  }

  Future<RTCPeerConnection> _peer(String peerId) async {
    final existing = _peers[peerId];
    if (existing != null) return existing;
    final pc = await createPeerConnection({
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
      'sdpSemantics': 'unified-plan',
    });
    for (final track in _localStream!.getAudioTracks()) {
      await pc.addTrack(track, _localStream!);
    }
    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null) {
        unawaited(_send(peerId, {
          'type': 'candidate', 'candidate': candidate.toMap(),
        }));
      }
    };
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) _remoteStreams[peerId] = event.streams.first;
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _dropPeer(peerId);
      }
    };
    _peers[peerId] = pc;
    _participants.add(participantCount);
    return pc;
  }

  Future<void> _makeOffer(String peerId) async {
    final pc = await _peer(peerId);
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _send(peerId, {'type': 'offer', 'sdp': offer.sdp});
  }

  Future<void> _handleSignal(Map<String, dynamic> payload) async {
    if (_closed) return;
    final from = payload['from'] as String?;
    final to = payload['to'] as String?;
    if (from == null || to != _db.auth.currentUser?.id || from == to) return;
    final pc = await _peer(from);
    switch (payload['type']) {
      case 'offer':
        await pc.setRemoteDescription(RTCSessionDescription(payload['sdp'] as String, 'offer'));
        final answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await _send(from, {'type': 'answer', 'sdp': answer.sdp});
        break;
      case 'answer':
        await pc.setRemoteDescription(RTCSessionDescription(payload['sdp'] as String, 'answer'));
        break;
      case 'candidate':
        final c = Map<String, dynamic>.from(payload['candidate'] as Map);
        await pc.addCandidate(RTCIceCandidate(c['candidate'] as String?, c['sdpMid'] as String?, c['sdpMLineIndex'] as int?));
        break;
    }
  }

  Future<void> _send(String to, Map<String, dynamic> data) async {
    final user = _db.auth.currentUser;
    if (user == null || _channel == null) return;
    await _channel!.sendBroadcastMessage(event: 'voice_signal', payload: {
      ...data, 'from': user.id, 'to': to,
    });
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    for (final track in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
  }

  Future<void> _dropPeer(String id) async {
    await _peers.remove(id)?.close();
    final stream = _remoteStreams.remove(id);
    await stream?.dispose();
    _participants.add(participantCount);
  }

  Future<void> leave() async {
    if (_closed) return;
    _closed = true;
    await _channel?.unsubscribe();
    for (final id in _peers.keys.toList()) {
      await _dropPeer(id);
    }
    await _localStream?.dispose();
    _localStream = null;
    await _participants.close();
  }
}
