package forwarding_lookalike

import (
	stdcontext "context"
	"net/http"
)

type contextSource struct{ owner stdcontext.Context }

func (source contextSource) Background() stdcontext.Context {
	return source.owner
}

func ForwardWithSource(incoming *http.Request, target string, context contextSource) (*http.Request, error) {
	return http.NewRequestWithContext(context.Background(), incoming.Method, target, incoming.Body)
}
