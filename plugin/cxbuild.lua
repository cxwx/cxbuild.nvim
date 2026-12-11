-- lazy cmd 触发载入后建 :CxBuild; require("cxbuild").setup() 也会建(幂等)
require("cxbuild").command()
