import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:prosync/features/squads/models/chat_models.dart';
import 'package:prosync/features/squads/models/squad_models.dart';
import 'package:prosync/features/quests/models/task_enums.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;

class SquadProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final auth.FirebaseAuth _auth = auth.FirebaseAuth.instance;
  final Map<String, ChatUser> _userCache = {};

  // --- SQUAD MANAGEMENT ---

  Stream<List<Squad>> getSquads(String userId) {
    return _firestore
        .collection('squads')
        .where('members', arrayContains: userId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) => Squad.fromFirestore(doc)).toList();
    });
  }

  Future<void> createSquad(String name, String creatorId) async {
    final newSquadRef = _firestore.collection('squads').doc();
    final newSquad = Squad(
      id: newSquadRef.id,
      name: name,
      level: 1,
      members: [creatorId],
      gradientIndex: Random().nextInt(10),
      createdAt: DateTime.now(),
    );
    await newSquadRef.set(newSquad.toFirestore());
    await newSquadRef.collection('members_data').doc(creatorId).set({'xp': 0});
  }

  Future<void> joinSquad(String squadId, String userId) async {
    final squadDocRef = _firestore.collection('squads').doc(squadId);
    final squadDoc = await squadDocRef.get();
    if (!squadDoc.exists) {
      throw Exception('Squad with that ID not found.');
    }
    final squadName = squadDoc.data()?['name'] ?? 'a squad';

    await squadDocRef.update({
      'members': FieldValue.arrayUnion([userId])
    });

    await squadDocRef.collection('members_data').doc(userId).set({'xp': 0});

    await _firestore
        .collection('users')
        .doc(userId)
        .collection('notifications')
        .add({
      'title': 'You joined a new squad!',
      'body': 'You are now a member of "$squadName".',
      'createdAt': Timestamp.now(),
      'isRead': false,
      'type': 'squad_join',
      'metadata': {'squadId': squadId},
    });
  }

  Future<void> leaveSquad(String squadId, String userId) async {
    await _firestore.collection('squads').doc(squadId).update({
      'members': FieldValue.arrayRemove([userId])
    });
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('members_data')
        .doc(userId)
        .delete();
  }

  Future<void> addMemberByEmail(String squadId, String email) async {
    final userQuery = await _firestore
        .collection('users')
        .where('email', isEqualTo: email)
        .limit(1)
        .get();

    if (userQuery.docs.isEmpty) {
      throw Exception('User with that email not found.');
    }
    final userId = userQuery.docs.first.id;

    final squadDoc = await _firestore.collection('squads').doc(squadId).get();
    if (!squadDoc.exists) {
      throw Exception('Squad not found.');
    }
    final squadName = squadDoc.data()?['name'] ?? 'a squad';

    await _firestore.collection('squads').doc(squadId).update({
      'members': FieldValue.arrayUnion([userId])
    });

    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('members_data')
        .doc(userId)
        .set({'xp': 0});

    await _firestore
        .collection('users')
        .doc(userId)
        .collection('notifications')
        .add({
      'title': 'You\'ve been added to a squad!',
      'body': 'You are now a member of "$squadName".',
      'createdAt': Timestamp.now(),
      'isRead': false,
      'type': 'squad_invite',
      'metadata': {'squadId': squadId},
    });
  }

  // --- USER DATA ---

  ChatUser? getUserById(String id) {
    return _userCache[id];
  }

  Future<void> fetchAndCacheUsers(List<String> userIds) async {
    final Set<String> idsToFetch = userIds.toSet();

    for (String id in idsToFetch) {
      if (_userCache.containsKey(id) && _userCache[id]!.name != 'Guest User')
        continue;

      final doc = await _firestore.collection('users').doc(id).get();

      if (doc.exists) {
        final data = doc.data()!;
        final name = data['name'] ?? 'Unknown User';
        _userCache[id] = ChatUser(
          id: id,
          name: name,
          initials: name.isNotEmpty ? name[0].toUpperCase() : '?',
          color: Colors.primaries[id.hashCode % Colors.primaries.length],
          xp: 0,
        );
      } else {
        _userCache[id] = ChatUser(
          id: id,
          name: 'Guest User',
          initials: 'G',
          color: Colors.grey,
          xp: 0,
        );
      }
    }
    notifyListeners();
  }

  Stream<List<ChatUser>> getSquadLeaderboard(String squadId) {
    return _firestore
        .collection('squads')
        .doc(squadId)
        .collection('members_data')
        .snapshots()
        .asyncMap((snapshot) async {
      if (snapshot.docs.isEmpty) return [];

      final memberIds = snapshot.docs.map((doc) => doc.id).toList();
      await fetchAndCacheUsers(memberIds);

      final leaderboard = snapshot.docs
          .map((doc) {
            final userData = _userCache[doc.id];
            if (userData == null) return null;

            final squadData = doc.data();
            return ChatUser(
              id: userData.id,
              name: userData.name,
              initials: userData.initials,
              color: userData.color,
              xp: squadData['xp'] ?? 0,
            );
          })
          .whereType<ChatUser>()
          .toList();

      leaderboard.sort((a, b) => b.xp.compareTo(a.xp));
      return leaderboard;
    });
  }

  Future<void> _updateSquadMemberXp(
      String squadId, String userId, int xpToAdd) async {
    final memberRef = _firestore
        .collection('squads')
        .doc(squadId)
        .collection('members_data')
        .doc(userId);
    await memberRef
        .set({'xp': FieldValue.increment(xpToAdd)}, SetOptions(merge: true));
  }

  // --- SHARED QUESTS (SINGLE TASKS) ---

  Stream<List<SharedQuest>> getQuestsForSquad(String squadId) {
    return _firestore
        .collection('squads')
        .doc(squadId)
        .collection('quests')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => SharedQuest.fromFirestore(doc))
          .toList();
    });
  }

  Future<void> createSharedQuest(String squadId, SharedQuest quest) async {
    final newDoc =
        _firestore.collection('squads').doc(squadId).collection('quests').doc();
    quest.id = newDoc.id;
    quest.gradientIndex = Random().nextInt(10);
    await newDoc.set(quest.toFirestore());
  }

  Future<void> updateSharedQuest(String squadId, SharedQuest quest) async {
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('quests')
        .doc(quest.id)
        .update(quest.toFirestore());
  }

  Future<void> deleteSharedQuest(String squadId, String questId) async {
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('quests')
        .doc(questId)
        .delete();
  }

  Future<void> toggleSharedQuestStatus(String squadId, String questId) async {
    final docRef = _firestore
        .collection('squads')
        .doc(squadId)
        .collection('quests')
        .doc(questId);
    final doc = await docRef.get();
    if (doc.exists) {
      final quest = SharedQuest.fromFirestore(doc);
      final newStatus = !quest.isDone;

      const xpPerTask = 10;
      final xpChange = newStatus ? xpPerTask : -xpPerTask;

      for (var assigneeId in quest.assignees) {
        await _updateSquadMemberXp(squadId, assigneeId, xpChange);
      }

      await docRef.update({
        'isDone': newStatus,
        'completedAt': newStatus ? Timestamp.now() : null,
      });
    }
  }

  Future<void> setQuestTimerState(
      String squadId, String questId, TimerState state) async {
    final docRef = _firestore
        .collection('squads')
        .doc(squadId)
        .collection('quests')
        .doc(questId);

    if (state == TimerState.stopped) {
      final doc = await docRef.get();
      if (doc.exists) {
        final quest = SharedQuest.fromFirestore(doc);
        if (!quest.isDone) {
          await toggleSharedQuestStatus(squadId, questId);
        } else {
          await docRef.update({'timerState': state.toString()});
        }
      }
    } else {
      await docRef.update({'timerState': state.toString()});
    }
  }

  // --- SQUAD LONG QUESTS (PROJECTS) ---

  Future<void> createSquadLongQuest(
      String squadId, SquadLongQuest quest) async {
    final newDoc = _firestore
        .collection('squads')
        .doc(squadId)
        .collection('longQuests')
        .doc();
    await newDoc.set(quest.toFirestore());
  }

  Stream<List<SquadLongQuest>> getSquadLongQuests(String squadId) {
    return _firestore
        .collection('squads')
        .doc(squadId)
        .collection('longQuests')
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => SquadLongQuest.fromFirestore(doc))
          .toList();
    });
  }

  Future<void> updateSquadLongQuest(
      String squadId, SquadLongQuest quest) async {
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('longQuests')
        .doc(quest.id)
        .update(quest.toFirestore());
  }

  Future<void> deleteSquadLongQuest(String squadId, String questId) async {
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('longQuests')
        .doc(questId)
        .delete();
  }

  Future<void> updateSquadLongQuestName(
      String squadId, String questId, String newName) async {
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('longQuests')
        .doc(questId)
        .update({'name': newName});
  }

  Future<void> addChapterToSquadLongQuest(
      String squadId, SquadLongQuest quest, String chapterName) async {
    quest.chapters.add(SquadChapter(name: chapterName));
    await updateSquadLongQuest(squadId, quest);
  }

  Future<void> addTopicToSquadChapter(String squadId, SquadLongQuest quest,
      SquadChapter chapter, String topicName) async {
    chapter.topics.add(SquadTopic(title: topicName));
    await updateSquadLongQuest(squadId, quest);
  }

  Future<void> addUnitToSquadTopic(String squadId, SquadLongQuest quest,
      SquadTopic topic, String unitName) async {
    topic.units.add(SquadUnit(title: unitName));
    await updateSquadLongQuest(squadId, quest);
  }

  Future<void> toggleSquadTopic(
      String squadId, SquadLongQuest quest, SquadTopic topic) async {
    final wasDone = topic.isDone;
    topic.isDone = !topic.isDone;
    for (var unit in topic.units) {
      unit.isDone = topic.isDone;
    }

    if (!wasDone && topic.isDone) {
      for (var assigneeId in quest.assignees) {
        await _updateSquadMemberXp(squadId, assigneeId, 5); // 5 XP for a topic
      }
    }
    await updateSquadLongQuest(squadId, quest);
  }

  Future<void> toggleSquadUnit(
      String squadId, SquadLongQuest quest, SquadUnit unit) async {
    final wasDone = unit.isDone;
    unit.isDone = !unit.isDone;
    if (!wasDone && unit.isDone) {
      for (var assigneeId in quest.assignees) {
        await _updateSquadMemberXp(squadId, assigneeId, 1); // 1 XP for a unit
      }
    }
    await updateSquadLongQuest(squadId, quest);
  }

  // --- CHAT ---

  Stream<List<ChatMessage>> getChatMessages(String squadId) {
    return _firestore
        .collection('squads')
        .doc(squadId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => ChatMessage.fromFirestore(doc))
          .toList();
    });
  }

  Future<void> sendMessage({
    required String squadId,
    required String text,
    required String senderId,
    required String senderName,
    String? replyToMessageId,
    String? replyToText,
    String? replyToSenderName,
  }) async {
    if (text.trim().isEmpty) return;
    final newMessage = ChatMessage(
      id: '',
      text: text.trim(),
      senderId: senderId,
      senderName: senderName,
      timestamp: Timestamp.now(),
      replyToMessageId: replyToMessageId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
    );
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('messages')
        .add(newMessage.toFirestore());
  }

  Future<void> deleteMessage(String squadId, String messageId) async {
    await _firestore
        .collection('squads')
        .doc(squadId)
        .collection('messages')
        .doc(messageId)
        .delete();
  }

  Future<void> toggleReaction(
      String squadId, String messageId, String emoji, String userId) async {
    final docRef = _firestore
        .collection('squads')
        .doc(squadId)
        .collection('messages')
        .doc(messageId);
    return _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(docRef);
      if (!snapshot.exists) throw Exception("Message does not exist!");
      final messageData = snapshot.data()!;
      final reactions =
          Map<String, List<dynamic>>.from(messageData['reactions'] ?? {});
      final userList = List<String>.from(reactions[emoji] ?? []);
      if (userList.contains(userId)) {
        userList.remove(userId);
      } else {
        userList.add(userId);
      }
      if (userList.isEmpty) {
        reactions.remove(emoji);
      } else {
        reactions[emoji] = userList;
      }
      transaction.update(docRef, {'reactions': reactions});
    });
  }
}
