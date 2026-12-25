.class public final Ltest/ReaderCost;
.super Ljava/lang/Object;

# External ART observer, never part of the app. Arguments are alternating
# request and exact expected reply paths, then the number of repetitions.
.method private static text(Ljava/lang/String;)Ljava/lang/String;
    .registers 4
    new-instance v0, Ljava/io/File;
    invoke-direct {v0, p0}, Ljava/io/File;-><init>(Ljava/lang/String;)V
    invoke-virtual {v0}, Ljava/io/File;->toPath()Ljava/nio/file/Path;
    move-result-object v0
    invoke-static {v0}, Ljava/nio/file/Files;->readAllBytes(Ljava/nio/file/Path;)[B
    move-result-object v0
    new-instance v1, Ljava/lang/String;
    const-string v2, "UTF-8"
    invoke-direct {v1, v0, v2}, Ljava/lang/String;-><init>([BLjava/lang/String;)V
    return-object v1
.end method

.method private static allocated()J
    .registers 2
    const-string v0, "art.gc.bytes-allocated"
    invoke-static {v0}, Ldalvik/system/VMDebug;->getRuntimeStat(Ljava/lang/String;)Ljava/lang/String;
    move-result-object v0
    invoke-static {v0}, Ljava/lang/Long;->parseLong(Ljava/lang/String;)J
    move-result-wide v0
    return-wide v0
.end method

.method public static main([Ljava/lang/String;)V
    .registers 16
    array-length v0, p0
    add-int/lit8 v0, v0, -0x1
    # One path uses the same file-in / exact-reply-out protocol as CheckedRequest.
    if-nez v0, :measure
    aget-object v5, p0, v0
    invoke-static {v5}, Ltest/ReaderCost;->text(Ljava/lang/String;)Ljava/lang/String;
    move-result-object v5
    invoke-static {v5}, LIdric/Generated;->application_request(Ljava/lang/String;)Ljava/lang/String;
    move-result-object v5
    sget-object v2, Ljava/lang/System;->out:Ljava/io/PrintStream;
    invoke-virtual {v2, v5}, Ljava/io/PrintStream;->print(Ljava/lang/String;)V
    return-void
    :measure
    if-lez v0, :fail
    and-int/lit8 v1, v0, 1
    if-nez v1, :fail
    aget-object v1, p0, v0
    invoke-static {v1}, Ljava/lang/Integer;->parseInt(Ljava/lang/String;)I
    move-result v1
    if-lez v1, :fail
    sget-object v2, Ljava/lang/System;->out:Ljava/io/PrintStream;
    const-string v3, "\t"
    const/4 v4, 0
    :loop
    aget-object v5, p0, v4
    invoke-static {v5}, Ltest/ReaderCost;->text(Ljava/lang/String;)Ljava/lang/String;
    move-result-object v5
    add-int/lit8 v6, v4, 1
    aget-object v6, p0, v6
    invoke-static {v6}, Ltest/ReaderCost;->text(Ljava/lang/String;)Ljava/lang/String;
    move-result-object v6
    const/4 v7, 0
    :trial
    invoke-static {}, Ltest/ReaderCost;->allocated()J
    move-result-wide v8
    invoke-static {}, Ljava/lang/System;->nanoTime()J
    move-result-wide v10
    invoke-static {v5}, LIdric/Generated;->application_request(Ljava/lang/String;)Ljava/lang/String;
    move-result-object v12
    invoke-static {}, Ljava/lang/System;->nanoTime()J
    move-result-wide v13
    sub-long/2addr v13, v10
    invoke-static {}, Ltest/ReaderCost;->allocated()J
    move-result-wide v10
    sub-long/2addr v10, v8
    invoke-virtual {v6, v12}, Ljava/lang/String;->equals(Ljava/lang/Object;)Z
    move-result v12
    if-eqz v12, :fail
    aget-object v12, p0, v4
    invoke-virtual {v2, v12}, Ljava/io/PrintStream;->print(Ljava/lang/String;)V
    invoke-virtual {v2, v3}, Ljava/io/PrintStream;->print(Ljava/lang/String;)V
    invoke-virtual {v2, v7}, Ljava/io/PrintStream;->print(I)V
    invoke-virtual {v2, v3}, Ljava/io/PrintStream;->print(Ljava/lang/String;)V
    invoke-virtual {v2, v13, v14}, Ljava/io/PrintStream;->print(J)V
    invoke-virtual {v2, v3}, Ljava/io/PrintStream;->print(Ljava/lang/String;)V
    invoke-virtual {v2, v10, v11}, Ljava/io/PrintStream;->println(J)V
    add-int/lit8 v7, v7, 1
    if-lt v7, v1, :trial
    add-int/lit8 v4, v4, 2
    if-lt v4, v0, :loop
    return-void
    :fail
    new-instance v0, Ljava/lang/AssertionError;
    invoke-direct {v0}, Ljava/lang/AssertionError;-><init>()V
    throw v0
.end method
