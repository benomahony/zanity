import java.util.concurrent.TimeUnit;

class TimedLock {
    void releasesWithoutProof(java.util.concurrent.locks.ReentrantLock lock) throws InterruptedException {
        try {
            lock.tryLock(1, TimeUnit.SECONDS);
        } finally {
            lock.unlock();
        }
    }

    boolean guarded(java.util.concurrent.locks.ReentrantLock lock) throws InterruptedException {
        if (!lock.tryLock(1, TimeUnit.MILLISECONDS)) return false;
        try {
            return true;
        } finally {
            lock.unlock();
        }
    }

    void ordinaryLock(java.util.concurrent.locks.ReentrantLock lock) {
        lock.lock();
        try {
            return;
        } finally {
            lock.unlock();
        }
    }

    void lockIsChecked(java.util.concurrent.locks.ReentrantLock lock) throws InterruptedException {
        boolean acquired = false;
        try {
            acquired = lock.tryLock(1, TimeUnit.SECONDS);
        } finally {
            if (acquired) lock.unlock();
        }
    }

    void differentContract(Custom lock) {
        try {
            lock.tryLock(1, TimeUnit.SECONDS);
        } finally {
            lock.unlock();
        }
    }

    static class Custom {
        void tryLock(long id, TimeUnit unit) {}
        void unlock() {}
    }
}
