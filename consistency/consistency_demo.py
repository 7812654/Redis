#!/usr/bin/env python3
import time
import redis
import pymysql

MYSQL_CONF = {
    "host": "127.0.0.1",
    "user": "root",
    "password": "MySQL@2025",
    "database": "redis_demo",
    "charset": "utf8mb4",
    "autocommit": True,
}
REDIS_CONF = {
    "host": "127.0.0.1",
    "port": 6379,
    "password": "Redis@2025",
    "decode_responses": True,
}
r = redis.Redis(**REDIS_CONF)

def get_user(uid):
    key = f"user:{uid}"
    cached = r.get(key)
    if cached is not None:
        print(f"[CACHE HIT] {key} -> {cached}")
        return cached
    print(f"[CACHE MISS] {key}, query MySQL")
    conn = pymysql.connect(**MYSQL_CONF)
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT name FROM users WHERE id=%s", (uid,))
            row = cur.fetchone()
    finally:
        conn.close()
    if not row:
        return None
    name = row[0]
    r.setex(key, 60, name)
    print(f"[CACHE FILL] {key} -> {name} (TTL 60s)")
    return name

def update_user(uid, new_name):
    key = f"user:{uid}"
    conn = pymysql.connect(**MYSQL_CONF)
    try:
        with conn.cursor() as cur:
            cur.execute("UPDATE users SET name=%s WHERE id=%s", (new_name, uid))
    finally:
        conn.close()
    print(f"[DB UPDATE] user:{uid} -> {new_name}")
    r.delete(key)
    print(f"[CACHE DEL] {key} (first)")
    time.sleep(0.5)
    r.delete(key)
    print(f"[CACHE DEL] {key} (second, delayed double delete)")

def check(uid):
    key = f"user:{uid}"
    conn = pymysql.connect(**MYSQL_CONF)
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT name FROM users WHERE id=%s", (uid,))
            row = cur.fetchone()
    finally:
        conn.close()
    db_val = row[0] if row else None
    cache_val = r.get(key)
    print(f"[CHECK] MySQL={db_val}, Redis={cache_val}, consistent={db_val == cache_val}")

if __name__ == "__main__":
    uid = 1
    print("=== 1. 首次读：miss，回填 ===")
    get_user(uid); check(uid)
    print("\n=== 2. 再次读：hit ===")
    get_user(uid)
    print("\n=== 3. 更新 MySQL 并删除缓存 ===")
    update_user(uid, "alice_updated"); check(uid)
    print("\n=== 4. 更新后首次读：重新回填 ===")
    get_user(uid); check(uid)
