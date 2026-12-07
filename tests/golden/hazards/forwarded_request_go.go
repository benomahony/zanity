package forwarding

import (
	"context"
	"io"
	"net/http"
	"time"
)

func ForwardFresh(incoming *http.Request, target string) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target, incoming.Body)
}

func ForwardPlaceholder(incoming *http.Request, target string) (*http.Request, error) {
	return http.NewRequestWithContext(context.TODO(), incoming.Method, target, incoming.Body)
}

func ForwardInherited(incoming *http.Request, target string) (*http.Request, error) {
	return http.NewRequestWithContext(incoming.Context(), incoming.Method, target, incoming.Body)
}

func ForwardBounded(incoming *http.Request, target string) (*http.Request, context.CancelFunc, error) {
	budget, cancel := context.WithTimeout(incoming.Context(), time.Second)
	outgoing, err := http.NewRequestWithContext(budget, incoming.Method, target, incoming.Body)
	if err != nil {
		cancel()
		return nil, nil, err
	}
	return outgoing, cancel, nil
}

func StartIndependent(target string) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), http.MethodGet, target, nil)
}

type contextProvider struct{ incoming *http.Request }

func (provider contextProvider) Background() context.Context {
	return provider.incoming.Context()
}

func ForwardWithProvider(incoming *http.Request, target string, context contextProvider) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target, incoming.Body)
}

type requestFactory struct{ incoming *http.Request }

func (factory requestFactory) NewRequestWithContext(_ context.Context, method, target string, body io.Reader) (*http.Request, error) {
	return http.NewRequestWithContext(factory.incoming.Context(), method, target, body)
}

func ForwardWithFactory(incoming *http.Request, target string, http requestFactory) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target, incoming.Body)
}

func ForwardDifferentBody(incoming, other *http.Request, target string) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target, other.Body)
}

func ForwardThroughDestinationFactory(incoming *http.Request, target func() string) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target(), incoming.Body)
}
