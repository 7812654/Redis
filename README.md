# Redis 部署与监控实践

## 项目简介
CentOS 源码编译 Redis 6.2.12，配置 RDB + AOF 混合持久化，搭建一主一从，
编写监控脚本采集核心指标，并用 Python 演示缓存与 MySQL 的一致性。

## 目录结构
    Redis/
    ├── conf/
    │   ├── redis-master.conf
    │   └── redis-replica.conf
    ├── scripts/
    │   └── redis_monitor.sh
    ├── consistency/
    │   └── consistency_demo.py
    ├── reports/
    │   └── monitor_report.txt
    └── README.md

## 快速开始

### 编译安装
    cd /tmp
    wget https://download.redis.io/releases/redis-6.2.12.tar.gz
    tar xzf redis-6.2.12.tar.gz && cd redis-6.2.12
    make -j$(nproc)
    make install PREFIX=/opt/redis/6.2.12
    ln -sfn /opt/redis/6.2.12 /opt/redis/current

### 启动主从
    mkdir -p /var/lib/redis /var/lib/redis-replica
    /opt/redis/current/bin/redis-server /root/Redis/conf/redis-master.conf
    /opt/redis/current/bin/redis-server /root/Redis/conf/redis-replica.conf

### 监控
    cd /root/Redis/scripts
    ./redis_monitor.sh
    cat /root/Redis/reports/monitor_report.txt

### 一致性演示
    cd /root/Redis/consistency
    python3 consistency_demo.py

## 持久化配置
- RDB：save 900 1 / 300 10 / 60 10000
- AOF：appendonly yes，appendfsync everysec
- 混合持久化：aof-use-rdb-preamble yes

## 主从配置
- 从节点 replicaof 127.0.0.1 6379 + masterauth Redis@2025
- replica-read-only yes，从节点只读
- 验证：主节点 connected_slaves:1，从节点 master_link_status:up

## 监控指标说明

### used_memory
INFO memory 中 Redis 实际占用内存字节数。与 maxmemory 对比判断压力：
- 小于 70%：正常
- 70% ~ 85%：Warning
- 大于 85%：Critical，排查大 key、过期策略或扩容

本项目设置 maxmemory 512mb + maxmemory-policy allkeys-lru。

### keyspace_hits / keyspace_misses
命中率 = keyspace_hits / (keyspace_hits + keyspace_misses)，反映缓存有效性：
- 大于 90%：健康
- 70% ~ 90%：关注
- 小于 70%：Warning，排查缓存穿透、过期时间过短、key 设计不合理

### connected_clients
INFO clients 当前客户端连接数（不含从节点）。结合 maxclients 看使用率，
大于 80% 告警，避免连接打满导致拒绝服务。常见原因是应用未关闭连接或连接池过大。

### rdb_last_bgsave_status
INFO persistence 最近一次 RDB 后台保存状态，ok 正常，err 失败。
出现 err 常见原因：
- 磁盘空间不足
- dir 目录无写权限
- fork 失败（内存不足或 vm.overcommit_memory=0）

配套查看 aof_enabled 和 aof_last_bgrewrite_status 确认 AOF 链路。

## 一致性方案
采用 Cache-Aside（旁路缓存）+ 延迟双删：
1. 读：先读缓存，miss 后读 MySQL 并回填（TTL 60s）
2. 写：先更新 MySQL，再删缓存；延迟 0.5s 后再次删除，降低并发读回填脏数据概率

consistency_demo.py 输出四次读写的 MySQL/Redis 对比，展示更新后最终一致。

## 复现步骤
1. 编译安装 Redis
2. 启动主从节点
3. 运行 scripts/redis_monitor.sh 生成报告
4. 准备 MySQL redis_demo.users 表
5. 运行 consistency/consistency_demo.py
