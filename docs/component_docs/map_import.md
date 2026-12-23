# 顶视图地图导入

## 目标

在建筑平面工作台左侧选择「导入地图」，可直接试用工业街区示例。点击建筑排除或恢复，滚轮缩放，右键平移。核对追加或替换、缺失参数使用的街区类型和待核对清单后，应用到顶视图。确认后可一次撤销，也可保存方案重开。

输入为 GeoJSON FeatureCollection。Polygon、MultiPolygon 使用 WGS84 经度、纬度顺序。局部米制样例在根对象声明 `pcg_units` 为 `m`，横轴向右，纵轴向下。使用建筑专用图层，确保每栋楼有唯一且稳定的 id。未提供 id 时以原始几何摘要临时标识。追加同一来源编号时跳过，首次经纬度导入以首个可用点为局部原点。无地理参照的已有方案与地理数据可能重叠。

从 building、use、building:levels、num_floors、levels、floor_height、eave_height、height 和 roof_height 等字段读取用途与尺寸。样例见 assets/map_samples/factory.geojson。当前只提交通过验证的轮廓。混合批次中未能建模的多边形随方案保存到 map_data.pending，不计入资产需求。若全部无效，保留原方案。原有「实验 → 平面图导入」继续可用。

## 修改记录

### 2026-12-24 · 本地地图预览

新增离线导入、选取、试建、整批回退和原始轮廓记录。新增 run_map_import.gd 与图形测试，覆盖无效轮廓、原点投影、保存和重开。
