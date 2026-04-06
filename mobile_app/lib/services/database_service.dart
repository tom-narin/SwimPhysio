import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class SwimSession {
  final int? id;
  final String startTime;
  final int durationMs;
  final int laps;
  final double poolLength;

  SwimSession({
    this.id,
    required this.startTime,
    required this.durationMs,
    required this.laps,
    required this.poolLength,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'start_time': startTime,
      'duration_ms': durationMs,
      'laps': laps,
      'pool_length': poolLength,
    };
  }
}

class SessionDataPoint {
  final int? id;
  final int sessionId;
  final String type; // 'HR' or 'IMU'
  final int timestampMs;
  final double val1; // HR or AccelX
  final double val2; // AccelY
  final double val3; // AccelZ

  SessionDataPoint({
    this.id,
    required this.sessionId,
    required this.type,
    required this.timestampMs,
    required this.val1,
    this.val2 = 0,
    this.val3 = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'session_id': sessionId,
      'type': type,
      'timestamp_ms': timestampMs,
      'val1': val1,
      'val2': val2,
      'val3': val3,
    };
  }
}

class DatabaseService {
  static Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  Future<Database> _initDB() async {
    String path = join(await getDatabasesPath(), 'swim_physio.db');
    return await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE sessions(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start_time TEXT,
            duration_ms INTEGER,
            laps INTEGER,
            pool_length REAL
          )
        ''');
        await db.execute('''
          CREATE TABLE data_points(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER,
            type TEXT,
            timestamp_ms INTEGER,
            val1 REAL,
            val2 REAL,
            val3 REAL,
            FOREIGN KEY (session_id) REFERENCES sessions (id) ON DELETE CASCADE
          )
        ''');
      },
    );
  }

  Future<int> insertSession(SwimSession session) async {
    final db = await database;
    return await db.insert('sessions', session.toMap());
  }

  Future<void> insertDataPoints(List<SessionDataPoint> points) async {
    final db = await database;
    final batch = db.batch();
    for (var p in points) {
      batch.insert('data_points', p.toMap());
    }
    await batch.commit(noResult: true);
  }

  Future<List<SwimSession>> getSessions() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('sessions', orderBy: 'start_time DESC');
    return List.generate(maps.length, (i) {
      return SwimSession(
        id: maps[i]['id'],
        startTime: maps[i]['start_time'],
        durationMs: maps[i]['duration_ms'],
        laps: maps[i]['laps'],
        poolLength: maps[i]['pool_length'],
      );
    });
  }

  Future<List<SessionDataPoint>> getDataPoints(int sessionId) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'data_points',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'timestamp_ms ASC',
    );
    return List.generate(maps.length, (i) {
      return SessionDataPoint(
        id: maps[i]['id'],
        sessionId: maps[i]['session_id'],
        type: maps[i]['type'],
        timestampMs: maps[i]['timestamp_ms'],
        val1: maps[i]['val1'],
        val2: maps[i]['val2'],
        val3: maps[i]['val3'],
      );
    });
  }

  Future<void> deleteSession(int id) async {
    final db = await database;
    await db.delete('sessions', where: 'id = ?', whereArgs: [id]);
  }
}
