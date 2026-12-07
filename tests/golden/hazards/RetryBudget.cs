using Polly;

class RetryBudget {
    void Unbounded(global::System.Action operation) {
        global::Polly.Policy.Handle<global::System.TimeoutException>().RetryForever().Execute(operation);
    }

    void UnboundedWithDelay(global::System.Action operation) {
        global::Polly.Policy.Handle<global::System.TimeoutException>()
            .WaitAndRetryForever(_ => global::System.TimeSpan.FromSeconds(1))
            .Execute(operation);
    }

    void Bounded(global::System.Action operation) {
        global::Polly.Policy.Handle<global::System.TimeoutException>().Retry(3).Execute(operation);
    }

    void Cancellable(global::System.Action<global::System.Threading.CancellationToken> operation, global::System.Threading.CancellationToken cancellationToken) {
        global::Polly.Policy.Handle<global::System.TimeoutException>().RetryForever().Execute(operation, cancellationToken);
    }

    void Composed(global::Polly.ISyncPolicy timeout, global::System.Action operation) {
        global::Polly.Policy.Wrap(timeout, global::Polly.Policy.Handle<global::System.TimeoutException>().RetryForever())
            .Execute(operation);
    }

    void Inherited(global::Polly.ISyncPolicy policy, global::System.Action operation) {
        policy.Execute(operation);
    }
}
