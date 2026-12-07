using System;
using Microsoft.AspNetCore.Http;
class HttpSuccess {
    static IResult Bad() {
        try { return Work(); }
        catch (Exception ex) {
            return global::Microsoft.AspNetCore.Http.Results.Ok("could not complete");
        }
    }
    static IResult Work() => global::Microsoft.AspNetCore.Http.Results.Ok("completed");
}
