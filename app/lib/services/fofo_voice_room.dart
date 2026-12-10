import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// WebRTC mesh transport for small FOFO rooms. TURN credentials are fetched
/// for each signed-in room member and are never embedded in the mobile app.
class FofoVoiceRoom {
  FofoVoiceRoom({required this.roomId, SupabaseClient? client})
      : _db = client ?? Supabase.instance.client;

  final String roomId;
  final SupabaseClient _db;
  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, Future<RTCPeerConnection>> _peerFutures = {};
  final Map<String, MediaStream> _remoteStreams = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  final Set<String> _hasRemoteDescription = {};
  final Set<String> _negotiating = {};
  final Set<String> _droppingPeers = {};
  MediaStream? _localStream;
  RealtimeChannel? _channel;
  _IceConfig? _iceConfig;
  bool _closed = false;
  bool _muted = false;
  bool turnAvailable = false;

  final connectionStatus = ValueNotifier<String>('جارٍ تجهيز الاتصال الصوتي');
  final _participants = StreamController<int>.broadcast();
  Stream<int> get participantChanges => _participants.stream;
  bool get isMuted => _muted;
  int get participantCount => _peers.length + 1;

  Future<void> join() async {
    final user = _db.auth.currentUser;
    if (user == null) throw StateError('يجب تسجيل الدخول أولاً');

    connectionStatus.value = 'جارٍ الانضمام إلى الغرفة';
    await _db.rpc('join_voice_room', params: {'p_room_id': roomId});

    _iceConfig = await _loadIceServers();
    turnAvailable = _iceConfig!.turnAvailable;
    connectionStatus.value = turnAvailable
        ? 'تم تجهيز خوادم الاتصال الآمن'
        : 'خادم TURN غير مضبوط؛ قد تفشل بعض شبكات الهاتف';

    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    await Helper.setSpeakerphoneOn(true);

    final ready = Completer<void>();
    _channel = _db.channel(
      'fofo-voice-$roomId',
      opts: const RealtimeChannelConfig(self: false, private: true),
    );
    _channel!
        .onBroadcast(event: 'voice_signal', callback: (payload) {
          unawaited(_safeHandleSignal(payload));
        })
        .onBroadcast(event: 'voice_join', callback: (payload) {
          final peerId = payload['user_id'] as String?;
          if (peerId != null && peerId != user.id) {
            unawaited(_makeOffer(peerId));
          }
        })
        .subscribe((status, error) {
          if (status == RealtimeSubscribeStatus.subscribed) {
            if (!ready.isCompleted) ready.complete();
            unawaited(_channel!.sendBroadcastMessage(
              event: 'voice_join',
              payload: {'user_id': user.id},
            ));
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.closed ||
              status == RealtimeSubscribeStatus.timedOut) {
            if (!ready.isCompleted) {
              ready.completeError(StateError(
                'تعذر الاتصال بقناة الصوت: ${error ?? status.name}',
              ));
            }
            connectionStatus.value = 'انقطع اتصال الإشارات الصوتية';
          }
        });

    try {
      await ready.future.timeout(const Duration(seconds: 20));
      connectionStatus.value = turnAvailable
          ? 'متصل بالغرفة - خوادم TURN جاهزة'
          : 'متصل بالغرفة - يلزم إعداد TURN لبعض الشبكات';
    } catch (_) {
      await leave();
      rethrow;
    }
  }

  Future<_IceConfig> _loadIceServers() async {
    try {
      final response = await _db.functions.invoke(
        'voice-ice-config',
        body: {'room_id': roomId},
      );
      if (response.status < 200 || response.status >= 300) {
        throw StateError('تعذر تحميل إعدادات ICE');
      }
      final data = Map<String, dynamic>.from(response.data as Map);
      final servers = (data['iceServers'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      if (servers.isEmpty) throw StateError('لا توجد خوادم ICE');
      return _IceConfig(servers, data['turnAvailable'] == true);
    } catch (_) {
      // Fallback is useful for local testing only; STUN cannot relay media.
      return const _IceConfig([
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
      ], false);
    }
  }

  Future<RTCPeerConnection> _peer(String peerId) async {
    final existing = _peers[peerId];
    if (existing != null) return existing;
    final pending = _peerFutures[peerId];
    if (pending != null) return pending;
    final future = _createPeer(peerId);
    _peerFutures[peerId] = future;
    try {
      return await future;
    } catch (_) {
      _peerFutures.remove(peerId);
      rethrow;
    }
  }

  Future<RTCPeerConnection> _createPeer(String peerId) async {
    final pc = await createPeerConnection({
      'iceServers': _iceConfig!.servers,
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    });
    for (final track in _localStream!.getAudioTracks()) {
      await pc.addTrack(track, _localStream!);
    }
    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null) {
        unawaited(_send(peerId, {
          'type': 'candidate',
          'candidate': candidate.toMap(),
        }));
      }
    };
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteStreams[peerId] = event.streams.first;
        for (final track in event.streams.first.getAudioTracks()) {
          track.enabled = true;
        }
      }
      connectionStatus.value = 'الصوت الوارد نشط';
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        connectionStatus.value = 'الصوت متصل';
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        connectionStatus.value = 'انقطع الاتصال مؤقتاً؛ جارٍ الانتظار';
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        connectionStatus.value = 'فشل اتصال أحد المشاركين؛ جارٍ إعادة التفاوض';
        unawaited(_recoverPeer(peerId));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        unawaited(_dropPeer(peerId));
      }
    };
    _peers[peerId] = pc;
    if (!_participants.isClosed) _participants.add(participantCount);
    return pc;
  }

  Future<void> _makeOffer(String peerId) async {
    if (_closed || _negotiating.contains(peerId)) return;
    _negotiating.add(peerId);
    try {
      final pc = await _peer(peerId);
      if (pc.signalingState != RTCSignalingState.RTCSignalingStateStable) return;
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await _send(peerId, {'type': 'offer', 'sdp': offer.sdp});
    } finally {
      _negotiating.remove(peerId);
    }
  }

  Future<void> _safeHandleSignal(Map<String, dynamic> payload) async {
    try {
      await _handleSignal(payload);
    } catch (error) {
      connectionStatus.value = 'تعذر إتمام تفاوض الصوت: $error';
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> payload) async {
    if (_closed) return;
    final from = payload['from'] as String?;
    final to = payload['to'] as String?;
    if (from == null || to != _db.auth.currentUser?.id || from == to) return;

    final pc = await _peer(from);
    switch (payload['type']) {
      case 'offer':
        if (pc.signalingState != RTCSignalingState.RTCSignalingStateStable) return;
        await pc.setRemoteDescription(
          RTCSessionDescription(payload['sdp'] as String, 'offer'),
        );
        _hasRemoteDescription.add(from);
        await _flushCandidates(from, pc);
        final answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await _send(from, {'type': 'answer', 'sdp': answer.sdp});
        break;
      case 'answer':
        await pc.setRemoteDescription(
          RTCSessionDescription(payload['sdp'] as String, 'answer'),
        );
        _hasRemoteDescription.add(from);
        await _flushCandidates(from, pc);
        break;
      case 'candidate':
        final raw = Map<String, dynamic>.from(payload['candidate'] as Map);
        final candidate = RTCIceCandidate(
          raw['candidate'] as String?,
          raw['sdpMid'] as String?,
          raw['sdpMLineIndex'] as int?,
        );
        if (!_hasRemoteDescription.contains(from)) {
          (_pendingCandidates[from] ??= []).add(candidate);
        } else {
          await pc.addCandidate(candidate);
        }
        break;
    }
  }

  Future<void> _flushCandidates(String peerId, RTCPeerConnection pc) async {
    final queued = _pendingCandidates.remove(peerId) ?? [];
    for (final candidate in queued) {
      await pc.addCandidate(candidate);
    }
  }

  Future<void> _send(String to, Map<String, dynamic> data) async {
    final user = _db.auth.currentUser;
    final channel = _channel;
    if (_closed || user == null || channel == null) return;
    await channel.sendBroadcastMessage(event: 'voice_signal', payload: {
      ...data,
      'from': user.id,
      'to': to,
    });
  }

  Future<void> _recoverPeer(String peerId) async {
    if (_closed) return;
    await _dropPeer(peerId);
    final user = _db.auth.currentUser;
    if (user != null) {
      await _channel?.sendBroadcastMessage(
        event: 'voice_join',
        payload: {'user_id': user.id},
      );
    }
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    for (final track in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
  }

  Future<void> _dropPeer(String id) async {
    if (!_droppingPeers.add(id)) return;
    try {
      _peerFutures.remove(id);
      final pc = _peers.remove(id);
      final stream = _remoteStreams.remove(id);
      _pendingCandidates.remove(id);
      _hasRemoteDescription.remove(id);
      if (pc != null) await pc.close();
      await stream?.dispose();
      if (!_closed && !_participants.isClosed) {
        _participants.add(participantCount);
      }
    } finally {
      _droppingPeers.remove(id);
    }
  }

  Future<void> leave() async {
    if (_closed) return;
    _closed = true;
    connectionStatus.value = 'تمت مغادرة الصوت';
    await _channel?.unsubscribe();
    for (final id in _peers.keys.toList()) {
      await _dropPeer(id);
    }
    await _localStream?.dispose();
    _localStream = null;
    if (!_participants.isClosed) await _participants.close();
  }
}

class _IceConfig {
  const _IceConfig(this.servers, this.turnAvailable);
  final List<Map<String, dynamic>> servers;
  final bool turnAvailable;
}
