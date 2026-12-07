package response

import httplib "net/http"

func report(w httplib.ResponseWriter) {
	httplib.Error(w, "Internal failure.", 200)
	httplib.Error(w, "Missing record.", httplib.StatusOK)
	httplib.Error(w, "Invalid data.", 400)
	httplib.Error(w, "Internal failure.", httplib.StatusInternalServerError)
	httplib.Error(w, "Invalid data.", 0200)
}

type logger struct{}

func (logger) Error(w httplib.ResponseWriter, message string, status int) {}

func unrelated(w httplib.ResponseWriter, httplib logger) {
	httplib.Error(w, "Record.", 200)
}
