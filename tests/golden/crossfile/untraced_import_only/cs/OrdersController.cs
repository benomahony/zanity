using Microsoft.AspNetCore.Mvc;

public class OrdersController : ControllerBase
{
    [HttpGet("orders/{id}")]
    public string Order(string id)
    {
        return id;
    }
}
