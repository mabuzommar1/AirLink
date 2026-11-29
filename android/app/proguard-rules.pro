# WorkManager 2.7 / Room 2.2.5 is brought in by the ads SDK. Room creates this
# generated database reflectively. R8 full mode must retain its no-arg constructor.
-keep,allowoptimization class androidx.work.impl.WorkDatabase_Impl {
    public <init>();
}
